import Foundation
import OpenDiveCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What the person agreed to, and the key for it. Read anew for every sentence, so that a yes taken back counts at once.
public struct CloudChoice: Sendable {
    public var voice: Preferences.CloudVoice, key: String
    /// Whether a conversation answers with sound.
    public var isAloud: Bool
    public init(voice: Preferences.CloudVoice, key: String, isAloud: Bool = false) { (self.voice, self.key, self.isAloud) = (voice, key, isAloud) }

    /// Nil when everything stays on this Mac: they have not agreed, or there is no key.
    public init?(_ preferences: Preferences, key: String?) {
        guard let voice = preferences.cloudVoice, voice.provider == Gateway.provider, let key, !key.isEmpty else { return nil }
        self.init(voice: voice, key: key, isAloud: preferences.replies != .off)
    }

    /// Whether the sound of their voice goes there, and not only the text of our answers.
    public var hearsElsewhere: Bool { voice.hears != nil || voice.talks != nil }
}

public struct CloudVoiceError: Error, Sendable, Hashable, CustomStringConvertible {
    public var description: String
}

/// Speech at Vercel's AI Gateway, which passes it on to the maker of the model. The only one so far; `docs/ai-gateway/modalities`
/// in Vercel's documentation, and its own client for the conversation.
public struct Gateway: Sendable {
    public typealias Web = @Sendable (URLRequest) async throws -> (body: Data, status: Int)
    public typealias Dial = @Sendable (URLRequest) -> any Wire

    /// `Provider.id`.
    public static let provider = "vercel"
    /// Chosen by hand from what the free tier allows and answers fast. `eval/voice` compares them.
    public static let hears = "microsoft/mai-transcribe-2", talks = "openai/gpt-realtime-mini", speaks = "elevenlabs/eleven-flash-v2.5"
    static let voices = ["elevenlabs/": "hpp4J3VqNfWAUOO0d1Us", "openai/": "alloy", "inworld/": "Ashley", "google/": "Kore"]

    private static let address = "ai-gateway.vercel.sh/v4/ai/"
    let web: Web, dial: Dial

    public init(web: @escaping Web = Gateway.internet, dial: @escaping Dial = { URLSessionWire($0) }) { (self.web, self.dial) = (web, dial) }

    /// Nothing is written to disk, and nobody waits long: this Mac has an answer of its own.
    private static let session = {
        let c = URLSessionConfiguration.ephemeral
        (c.timeoutIntervalForRequest, c.timeoutIntervalForResource, c.urlCache, c.httpCookieStorage) = (5, 15, nil, nil)
        return URLSession(configuration: c)
    }()
    public static let internet: Web = { request in
        let (body, response) = try await session.data(for: request)
        return (body, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private static func request(_ scheme: String, _ path: String, _ key: String) -> URLRequest {
        var r = URLRequest(url: URL(string: scheme + "://" + address + path)!)
        r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        r.setValue("0.0.1", forHTTPHeaderField: "ai-gateway-protocol-version")
        return r
    }

    private func post<Answer: Decodable>(_ kind: String, model: String, key: String, _ body: some Encodable) async throws -> Answer {
        var r = Self.request("https", kind + "-model", key)
        r.httpMethod = "POST"
        r.setValue("4", forHTTPHeaderField: "ai-\(kind)-model-specification-version")
        r.setValue(model, forHTTPHeaderField: "ai-model-id")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONEncoder().encode(body)
        let (data, status) = try await web(r)
        guard status == 200 else { throw CloudVoiceError(description: Self.reason(data, status)) }
        do { return try JSONDecoder().decode(Answer.self, from: data) } catch { throw CloudVoiceError(description: "the answer of the voice service could not be read") }
    }

    /// Never with the key in it, whatever the service sends back.
    static func reason(_ body: Data, _ status: Int) -> String {
        struct Failure: Decodable { struct Inner: Decodable { var message: String? }; var error: Inner? }
        switch status {
        case 401: return "the voice service does not accept this key"
        case 402, 403: return "the voice service does not offer this model for this account"
        case 429: return "the voice service is busy or its limit is used up"
        default:
            let message = (try? JSONDecoder().decode(Failure.self, from: body))?.error?.message.map { ": " + ScreenText.clean($0, limit: 120) } ?? ""
            return "the voice service answered \(status)" + message
        }
    }

    // MARK: Text from sound, and sound from text

    func text(of sounds: [Sound], model: String, key: String) async throws -> String {
        struct Question: Encodable { var audio: Data, mediaType = "audio/wav" }
        struct Answer: Decodable { var text: String }
        let answer: Answer = try await post("transcription", model: model, key: key, Question(audio: Wave.file(Wave.pcm(Wave.samples(sounds, rate: 16_000)), rate: 16_000)))
        // Some mark the speaker in it: "<|speaker:0|> Open Notes."
        return answer.text.replacing(#/<\|[^|>]*\|>/#, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func sound(of text: String, model: String, key: String) async throws -> Data {
        struct Question: Encodable { var text: String, voice: String?, outputFormat = "mp3" }
        struct Answer: Decodable { var audio: Data }
        let answer: Answer = try await post("speech", model: model, key: key, Question(text: text, voice: Self.voices.first { model.hasPrefix($0.key) }?.value))
        guard !answer.audio.isEmpty else { throw CloudVoiceError(description: "the voice service sent no sound") }
        return answer.audio
    }

    // MARK: A conversation

    func conversation(model: String, key: String) -> any Wire {
        dial(Self.request("wss", "realtime-model?ai-model-id=" + (model.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? model), key))
    }
}

/// A line to a service that both sides write to.
public protocol Wire: Sendable {
    /// Whatever is sent before it is connected waits. Ends with an error when the line breaks.
    func send(_ text: String) async throws
    /// For one reader.
    func receive() async throws -> String
    /// At once. Whoever waits gets an error.
    func close()
}

public final class URLSessionWire: Wire {
    private let task: URLSessionWebSocketTask
    private static let session = URLSession(configuration: .ephemeral)

    public init(_ request: URLRequest) {
        task = Self.session.webSocketTask(with: request)
        task.maximumMessageSize = 4 << 20
        task.resume()
    }
    public func send(_ text: String) async throws { try await task.send(.string(text)) }
    public func receive() async throws -> String {
        try await withTaskCancellationHandler {
            switch try await task.receive() {
            case .string(let text): text
            case .data(let data): String(decoding: data, as: UTF8.self)
            @unknown default: ""
            }
        } onCancel: { task.cancel() }
    }
    public func close() { task.cancel(with: .normalClosure, reason: nil) }
    deinit { task.cancel() }
}
