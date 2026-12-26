import Foundation
import OpenDiveCore
import OpenDiveVoice
import Synchronization

/// A clock for listening that stands still until a test lets time pass. However slow the machine is, nothing is over too early.
public final class ScriptedTime: Sendable {
    private let time = Mutex(Duration.seconds(1_000))
    public init() {}
    public var now: Duration { time.withLock { $0 } }
    public func pass(_ duration: Duration) { time.withLock { $0 += duration } }
}

/// A microphone, a transcriber and a speaker that do what a test says, and count what was asked of them.
public final class ScriptedVoice: AudioSource, Transcriber, Speaker {
    private struct State {
        var microphone: AsyncThrowingStream<Sound, any Error>.Continuation?, openings = 0
        var outs: [Int: AsyncThrowingStream<Transcript, any Error>.Continuation] = [:], sentences = 0, heard: [Int: [Sound]] = [:], ended: Set<Int> = []
        var spoken: [String] = [], isSpeaking = false, othersPlay = false
    }
    private let state = Mutex(State())
    /// What the transcriber says when the sound of a sentence ends. Nil says nothing and leaves the sentence open.
    private let last: @Sendable (_ sentence: Int) -> String?

    public init(last: @escaping @Sendable (Int) -> String? = { _ in "" }) { self.last = last }

    public func parts(prepare: @escaping @Sendable () async throws -> Void = {}, load: @escaping @Sendable () async throws -> Void = {}) -> VoiceParts { VoiceParts(prepare: prepare, load: load, othersPlay: { [weak self] in self?.othersPlay ?? false }, source: self, transcriber: self, speaker: self) }

    /// Whether a video plays, as the Mac would say.
    public var othersPlay: Bool { get { state.withLock { $0.othersPlay } } set { state.withLock { $0.othersPlay = newValue } } }

    // MARK: Microphone

    public var isOpen: Bool { state.withLock { $0.microphone != nil } }
    public var openings: Int { state.withLock { $0.openings } }

    public func listen(_ mode: SessionState.Hearing.Mode) -> AsyncThrowingStream<Sound, any Error> {
        let (stream, out) = AsyncThrowingStream.makeStream(of: Sound.self)
        let mine = state.withLock { s in
            s.openings += 1
            s.microphone = out
            return s.openings
        }
        out.onTermination = { [weak self] _ in self?.state.withLock { s in if s.openings == mine { s.microphone = nil } } }
        return stream
    }

    /// A moment of noise from the microphone, or of quiet. False when nobody listens.
    @discardableResult public func sound(loud: Bool = false, seconds: Double = 0.02) -> Bool {
        let level: Float = loud ? 0.2 : 0.0005
        return sound(Sound(samples: (0..<Int(16_000 * seconds)).map { $0.isMultiple(of: 2) ? level : -level }))
    }
    @discardableResult public func sound(_ sound: Sound) -> Bool {
        guard let out = state.withLock({ $0.microphone }) else { return false }
        if case .terminated = out.yield(sound) { return false }
        return true
    }
    public func unplug(_ error: (any Error)? = nil) { state.withLock { $0.microphone }?.finish(throwing: error) }

    // MARK: Transcriber

    /// The sentence that is being listened to, counted from 1, and the sound it got.
    public var sentence: Int { state.withLock { $0.sentences } }
    public func sounds(of sentence: Int) -> [Sound] { state.withLock { $0.heard[sentence] ?? [] } }
    public func isOver(_ sentence: Int) -> Bool { state.withLock { $0.ended.contains(sentence) } }

    public func transcribe(_ sound: AsyncStream<Sound>) -> AsyncThrowingStream<Transcript, any Error> {
        let (stream, out) = AsyncThrowingStream.makeStream(of: Transcript.self)
        let number = state.withLock { s in
            s.sentences += 1
            s.outs[s.sentences] = out
            return s.sentences
        }
        let task = Task {
            for await new in sound { state.withLock { $0.heard[number, default: []].append(new) } }
            guard !Task.isCancelled else { return }
            state.withLock { _ = $0.ended.insert(number) }
            guard let last = last(number) else { return }
            out.yield(Transcript(last, isFinal: true))
            out.finish()
        }
        out.onTermination = { _ in task.cancel() }
        return stream
    }

    /// Without a number it is about the sentence that is being spoken.
    public func understand(_ text: String, isFinal: Bool = false, of number: Int? = nil) { state.withLock { $0.outs[number ?? $0.sentences] }?.yield(Transcript(text, isFinal: isFinal)) }
    public func giveUp(_ error: (any Error)? = nil, of number: Int? = nil) { state.withLock { $0.outs[number ?? $0.sentences] }?.finish(throwing: error) }

    // MARK: Speaker

    public var spoken: [String] { state.withLock { $0.spoken } }
    public var isSpeaking: Bool { state.withLock { $0.isSpeaking } }

    public func speak(_ text: String) async {
        state.withLock { $0.spoken.append(text); $0.isSpeaking = true }
        while isSpeaking, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
        state.withLock { $0.isSpeaking = false }
    }
    public func play(_ sound: Data) async -> Bool {
        await speak("sound of \(sound.count) bytes")
        return true
    }
    /// It speaks until a test has heard enough.
    public func endSpeech() { state.withLock { $0.isSpeaking = false } }
}
