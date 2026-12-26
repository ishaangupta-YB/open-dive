import OpenDiveCore

/// A moment of sound, one channel.
public struct Sound: Sendable, Hashable {
    public var samples: [Float], rate: Double
    /// When its last sample was recorded, on the clock of `Listener.uptime`. Nil: just now.
    public var end: Duration?
    public init(samples: [Float], rate: Double = 16_000, end: Duration? = nil) { (self.samples, self.rate, self.end) = (samples, rate, end) }
}

public protocol AudioSource: Sendable {
    /// The microphone is open exactly as long as somebody reads this. To stop reading closes it at once and waits for
    /// nothing. Ends with a `VoiceProblem` when there is nothing to hear with. Without a held key it should keep out what the
    /// Mac itself plays, as well as it can.
    func listen(_ mode: SessionState.Hearing.Mode) -> AsyncThrowingStream<Sound, any Error>
}

/// The whole sentence as far as it was understood. The final one is the last.
public struct Transcript: Sendable, Hashable {
    public var text: String, isFinal: Bool
    public init(_ text: String, isFinal: Bool = false) { self.text = text; self.isFinal = isFinal }
}

public protocol Transcriber: Sendable {
    /// One sentence, on this Mac. When the sound ends, the final transcript follows, empty if nothing was said. To stop
    /// reading gives it up at once.
    func transcribe(_ sound: AsyncStream<Sound>) -> AsyncThrowingStream<Transcript, any Error>
}

public protocol Speaker: Sendable {
    /// Returns when it is silent again. Cancelling silences it at once.
    func speak(_ text: String) async
}

/// What listening is made of. The Mac fills it in with Apple's parts, tests with scripted ones.
public struct VoiceParts: Sendable {
    /// Asks for what is missing. May wait for the person, and is cancelled
    /// when they change their mind. Throws a `VoiceProblem`.
    public var prepare: @Sendable () async throws -> Void
    /// Gets the speech model into memory. The microphone is open meanwhile, and what it hears waits.
    public var load: @Sendable () async throws -> Void
    /// The same ahead of time, without asking anybody anything.
    public var warmUp: @Sendable () async -> Void
    /// Whether another app plays sound that the microphone may hear. Asked several times a second. May hang.
    public var othersPlay: @Sendable () async -> Bool
    public var source: any AudioSource, transcriber: any Transcriber, speaker: any Speaker
    public init(prepare: @escaping @Sendable () async throws -> Void = {}, load: @escaping @Sendable () async throws -> Void = {}, warmUp: @escaping @Sendable () async -> Void = {},
                othersPlay: @escaping @Sendable () async -> Bool = { false }, source: any AudioSource, transcriber: any Transcriber, speaker: any Speaker) {
        (self.prepare, self.load, self.warmUp, self.othersPlay) = (prepare, load, warmUp, othersPlay)
        self.source = source
        self.transcriber = transcriber
        self.speaker = speaker
    }
}
