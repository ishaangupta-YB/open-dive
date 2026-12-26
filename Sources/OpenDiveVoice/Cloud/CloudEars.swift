import Foundation
import OpenDiveCore
import Synchronization

/// Understands a sentence at a service, if the person has agreed to that, and on this Mac besides.
///
/// This Mac always listens along. Its words are what the person sees while they speak, and "stop" must not wait for a network.
/// The service has the last word. When it fails or takes too long, what this Mac understood counts, so a sentence never gets lost.
/// Nothing leaves this Mac before the sentence is over. Only with a conversation, which is quicker, it does from the first sound on
/// that is louder than the room. A room in which nobody speaks is never sent.
public final class CloudEars: Transcriber {
    private let local: any Transcriber, gateway: Gateway, choice: @Sendable () async -> CloudChoice?
    private let patience: Duration
    /// Why the last sentence was understood on this Mac after all. Nil when the service did it.
    private let failure = Mutex<String?>(nil)
    public var problem: String? { failure.withLock { $0 } }

    public init(_ local: any Transcriber, gateway: Gateway = Gateway(), patience: Duration = .seconds(3), choice: @escaping @Sendable () async -> CloudChoice?) {
        (self.local, self.gateway, self.patience, self.choice) = (local, gateway, patience, choice)
    }

    public func transcribe(_ sound: AsyncStream<Sound>) -> AsyncThrowingStream<Transcript, any Error> {
        AsyncThrowingStream { out in
            let task = Task { [self] in
                do {
                    guard let choice = await choice(), choice.voice.hears ?? choice.voice.talks != nil else {
                        for try await transcript in local.transcribe(sound) { out.yield(transcript) }
                        return out.finish()
                    }
                    out.yield(try await understand(sound, choice) { out.yield($0) })
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    private func understand(_ sound: AsyncStream<Sound>, _ choice: CloudChoice, partial: @escaping @Sendable (Transcript) -> Void) async throws -> Transcript {
        let (copy, feed) = AsyncStream.makeStream(of: Sound.self)
        let own = Task { [local] in
            var last = "", isOver = false
            for try await t in local.transcribe(copy) {
                if t.isFinal { (last, isOver) = (t.text.isEmpty ? last : t.text, true) } else { last = t.text }
                // The last word too: it may be "stop", and that waits for no service.
                if !last.isEmpty { partial(Transcript(last)) }
            }
            guard isOver || last.isEmpty else { throw VoiceProblem.cutOff(last) }
            return last
        }
        var talk: Conversation?
        defer { feed.finish(); own.cancel(); talk?.close() }
        // They can take their yes back at any moment, also between two sentences, when the next one is already waited for.
        var checked = ContinuousClock.now - .seconds(1), isAgreed = true
        func agrees() async -> Bool {
            if isAgreed, ContinuousClock.now - checked > .milliseconds(100) {
                let now = await self.choice()?.voice
                isAgreed = now?.provider == choice.voice.provider && now?.hears == choice.voice.hears && now?.talks == choice.voice.talks
                checked = .now
                if !isAgreed { talk?.close(); talk = nil }
            }
            return isAgreed
        }
        var all: [Sound] = [], loudness = Loudness(), isLoud = false
        for await piece in sound {
            feed.yield(piece)
            guard await agrees() else { continue }
            isLoud = loudness.hear(piece).isLoud || isLoud
            if let talk { talk.hear(piece); continue }
            all.append(piece)
            // The half second before belongs to the first word. What is older is only the room.
            if !isLoud { while all.dropFirst().reduce(0, { $0 + $1.seconds }) > 0.5 { all.removeFirst() } }
            if isLoud, let model = choice.voice.talks {
                checked = .now - .seconds(1)
                guard await agrees() else { continue }
                let new = Conversation(gateway.conversation(model: model, key: choice.key), isAloud: choice.isAloud)
                all.forEach(new.hear)
                talk = new
            }
        }
        feed.finish()
        try Task.checkCancellation()

        checked = .now - .seconds(1)
        guard await agrees() else { return Transcript(try await withTaskCancellationHandler { try await own.value } onCancel: { own.cancel() }, isFinal: true) }

        // What this Mac hears nothing in, and what is no louder than the room, is nobody's business.
        let answer = Task { [gateway, all, isLoud, talk] () -> Transcript? in
            guard isLoud else { return nil }
            if let talk { return try await talk.answer() }
            return Transcript(try await gateway.text(of: all, model: choice.voice.hears ?? Gateway.hears, key: choice.key), isFinal: true)
        }
        let result = await answer.value(within: patience)
        switch result {
        case .success(let heard?) where !heard.text.isEmpty || heard.answer != nil:
            // A model that talks may also invent. Asked with "No, the second one" one wanted to be told more, as if the person had said so.
            // Without words of this Mac to compare with, its own are none.
            if talk != nil, !heard.text.isEmpty {
                let mine = try await own.value
                guard Self.agree(heard.text, mine) else {
                    failure.withLock { $0 = mine.isEmpty ? "this Mac had heard no words" : "the voice service had put it into other words" }
                    return Transcript(mine, isFinal: true)
                }
            }
            failure.withLock { $0 = nil }
            guard var answer = heard.answer else { return heard }
            answer.heard = (try? await own.value) ?? ""
            return Transcript("", isFinal: true, answer: answer)
        case .success: break
        case .failure(let error):
            try Task.checkCancellation()
            failure.withLock { $0 = (error as? CloudVoiceError)?.description ?? "the voice service could not be reached" }
        }
        return Transcript(try await withTaskCancellationHandler { try await own.value } onCancel: { own.cancel() }, isFinal: true)
    }
}

extension CloudEars {
    /// Whether a model's words are the sentence this Mac heard: most words of either are in the other, both say no or neither
    /// does, and nothing that sends, deletes or pays is in the model's alone. Names may differ.
    static func agree(_ model: String, _ mac: String) -> Bool {
        func words(_ s: String) -> [String] { s.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init) }
        let a = words(model), b = words(mac), no: Set = ["no", "not", "don't", "never", "without", "except", "nothing", "none", "doesn't", "won't", "can't", "cannot"]
        guard !a.isEmpty, !b.isEmpty, a.contains(where: no.contains) == b.contains(where: no.contains) else { return false }
        guard a.allSatisfy({ !Self.grave.contains($0) || b.contains($0) }) else { return false }
        return a.count(where: b.contains) * 2 >= a.count && b.count(where: a.contains) * 2 >= b.count
    }
}

extension CloudEars {
    private static let grave: Set<String> = ["delete", "erase", "remove", "clear", "empty", "trash", "discard", "send", "reply", "forward", "post", "publish", "share", "pay", "buy", "order", "purchase", "transfer", "book", "subscribe",
                                             "install", "uninstall", "format", "reset", "quit", "close", "shut", "restart", "cancel", "all", "everything", "every"]
}

extension Task where Failure == any Error {
    /// Its result, or an error after this long. Then it is cancelled, and nobody waits for it to notice.
    func value(within limit: Duration) async -> Result<Success, any Error> {
        let (first, out) = AsyncStream.makeStream(of: Result<Success, any Error>.self)
        let waits = Task<Void, Never> { out.yield(await self.result); out.finish() }
        let clock = Task<Void, Never> { try? await Task<Never, Never>.sleep(for: limit); out.yield(.failure(CloudVoiceError(description: "the voice service took too long"))); out.finish() }
        defer { waits.cancel(); clock.cancel(); self.cancel() }
        return await withTaskCancellationHandler {
            for await result in first { return result }
            return .failure(_Concurrency.CancellationError())
        } onCancel: { self.cancel(); out.finish() }
    }
}

/// Reads aloud with a voice from a service, if they agreed to that, and with this Mac's when that one fails.
public struct CloudMouth: Speaker {
    private let local: any Speaker, gateway: Gateway, choice: @Sendable () async -> CloudChoice?, patience: Duration

    public init(_ local: any Speaker, gateway: Gateway = Gateway(), patience: Duration = .milliseconds(2_500), choice: @escaping @Sendable () async -> CloudChoice?) {
        (self.local, self.gateway, self.patience, self.choice) = (local, gateway, patience, choice)
    }

    public func speak(_ text: String) async {
        if let choice = await choice(), let model = choice.voice.speaks {
            let sound = Task { [gateway] in try await gateway.sound(of: text, model: model, key: choice.key) }
            if case .success(let sound) = await sound.value(within: patience), !Task.isCancelled, await local.play(sound) { return }
        }
        guard !Task.isCancelled else { return }
        await local.speak(text)
    }

    public func play(_ sound: Data) async -> Bool { await local.play(sound) }
}
