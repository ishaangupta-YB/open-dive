import Foundation
import OpenDiveCore
import Synchronization

/// One sentence with a model that listens to the sound itself (speech to speech).
///
/// It cannot do anything. It has one tool, which hands the person's words to our own planner, and from there on everything is as if
/// they had been typed: the same policy, the same questions. Or it answers, and then nothing is done at all.
final class Conversation: Sendable {
    private let wire: any Wire, isAloud: Bool
    private let line: AsyncStream<String>.Continuation, sender: Task<Void, any Error>
    private static let rate = 24_000

    static let tool = "do_on_mac"
    static let instructions = """
    You write down one spoken sentence for \(Brand.name), an assistant that operates the user's Mac. Always call \(tool) with the words the user said, complete, unchanged, in the same order and language, \
    also when they correct themselves ("ten, no, twelve"), when it is short ("stop", "cancel that", "no, the second one", "wait"), when it is unclear, and when you think that something is missing. \
    You do not know what is on the screen or what is being done, so never ask back, never explain, never say that you will do something. \
    The only exception is pure small talk that asks for nothing, such as "thank you" or "good morning": answer that in one short sentence.
    """

    init(_ wire: any Wire, isAloud: Bool) {
        (self.wire, self.isAloud) = (wire, isAloud)
        let (lines, line) = AsyncStream.makeStream(of: String.self)
        self.line = line
        // One after the other, and nobody who speaks waits for the network.
        sender = Task { for await text in lines { try await wire.send(text) } }
        line.yield(Self.json(Event(type: "session-update", config: .init(instructions: Self.instructions, outputModalities: [isAloud ? "audio" : "text"]))))
    }

    func hear(_ sound: Sound) {
        line.yield(Self.json(Event(type: "input-audio-append", audio: Wave.pcm(Wave.samples([sound], rate: Double(Self.rate))))))
    }

    /// The sentence is over.
    func answer() async throws -> Transcript? {
        line.yield(Self.json(Event(type: "input-audio-commit")))
        line.yield(Self.json(Event(type: "response-create")))
        var words = "", sound = Data()
        while true {
            let event = try Self.read(try await wire.receive())
            switch event.type {
            case "function-call-arguments-done":
                struct Wish: Decodable { var instruction: String }
                guard event.name == Self.tool, let wish = try? JSONDecoder().decode(Wish.self, from: Data((event.arguments ?? "").utf8)) else { throw CloudVoiceError(description: "the voice service asked for something that does not exist") }
                return Transcript(wish.instruction, isFinal: true)
            case "audio-transcript-delta", "text-delta": words += event.delta ?? ""
            case "audio-delta": sound += Data(base64Encoded: event.delta ?? "") ?? Data()
            case "response-done":
                guard !words.isEmpty else { return nil }
                return Transcript("", isFinal: true, answer: .init(text: words, sound: sound.isEmpty ? nil : Wave.file(sound, rate: Self.rate)))
            case "error": throw CloudVoiceError(description: "the voice service failed" + (event.message.map { ": " + ScreenText.clean($0, limit: 120) } ?? ""))
            default: break
            }
        }
    }

    func close() {
        line.finish()
        sender.cancel()
        wire.close()
    }

    // MARK: What goes over the line

    private struct Event: Encodable {
        struct Format: Encodable { var type = "audio/pcm", rate = Conversation.rate }
        struct Config: Encodable {
            struct Tool: Encodable {
                struct Parameters: Encodable {
                    struct Property: Encodable { var type = "string", description = "What the user said, word for word." }
                    var type = "object", properties = ["instruction": Property()], required = ["instruction"]
                }
                var type = "function", name = Conversation.tool, description = "Hands the user's words to the part that operates the Mac.", parameters = Parameters()
            }
            var instructions: String, outputModalities: [String]
            /// The key, or our own pause, says when a sentence is over.
            var turnDetection = ["type": "disabled"], tools = [Tool()], inputAudioFormat = Format(), outputAudioFormat = Format()
        }
        var type: String, config: Config? = nil, audio: Data? = nil
    }
    private struct Reply: Decodable { var type: String, name: String?, arguments: String?, delta: String?, message: String? }

    private static func json(_ event: Event) -> String { (try? JSONEncoder().encode(event)).map { String(decoding: $0, as: UTF8.self) } ?? "" }
    private static func read(_ text: String) throws -> Reply { try JSONDecoder().decode(Reply.self, from: Data(text.utf8)) }
}
