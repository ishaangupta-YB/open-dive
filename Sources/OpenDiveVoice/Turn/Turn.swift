import OpenDiveCore

/// When a sentence begins and ends, and what follows from it. A value without a clock, a microphone or a model: it is told
/// what happened and when, and answers with what to do.
///
/// Two rules hold whatever happens: one sentence is at most one instruction, and nothing heard while we speak, or just
/// after, is ever one (S-23).
public struct Turn: Sendable {
    public typealias Time = Duration

    public struct Timing: Sendable {
        /// A sentence is over after this much quiet. Longer when it ends with a word such as "and".
        public var pause: Duration = .milliseconds(800), unfinished: Duration = .milliseconds(1_800)
        /// But not while the transcriber still finds words. In a room that never gets quiet, that alone decides.
        public var settled: Duration = .milliseconds(500), noisy: Duration = .milliseconds(2_200)
        /// How long the transcriber may take for its last word. Then what it had must do.
        public var final: Duration = .milliseconds(1_500)
        /// The room still echoes after we have spoken.
        public var echo: Duration = .milliseconds(600)
        /// Listening ends by itself when nobody has said a word for this long and no task runs, however loud the room.
        public var idle: Duration = .seconds(15), idleInNoise: Duration = .seconds(60)
        /// An open microphone gives sound all the time. If not, something is wrong with it.
        public var silent: Duration = .seconds(4)
        public init() {}
    }

    public enum Effect: Sendable, Hashable {
        /// A sentence may begin: give the sound to the transcriber.
        case listen
        /// The sentence is over: end its sound, and the final transcript will come.
        case finish
        /// Forget the sentence.
        case drop
        case instruct(String)
        case control(SpokenControl)
        /// Listening is over.
        case close(VoiceProblem?)
    }

    public private(set) var isOpen = false
    /// What was understood of the sentence so far.
    public private(set) var text = ""
    private let timing: Timing
    private var isWorking = false, isSpeaking = false
    /// After our own words, until the echo is gone.
    private var deafUntil: Time?
    /// The sound of the sentence has ended, and the last word on it is awaited.
    private var finishing: Time?
    /// The person said that this is all. Nothing follows.
    private var isLast = false
    /// What this sentence has already caused.
    private var acted: SpokenControl?
    private var began: Time = .zero, changed: Time = .zero, loud: Time?, sound: Time = .zero, idle: Time = .zero
    private var failures = 0

    public init(_ timing: Timing = Timing()) { self.timing = timing }

    /// Whether sound may reach the transcriber at all.
    public var takesSound: Bool { isOpen && !isSpeaking && deafUntil == nil }

    // MARK: What the person does

    public mutating func open(at now: Time) -> [Effect] {
        guard !isOpen else { return [] }
        (isOpen, isLast, loud, sound, idle, failures) = (true, false, nil, now, now, 0)
        if let until = deafUntil, now >= until { deafUntil = nil }
        return isSpeaking || deafUntil != nil ? [] : begin(now)
    }

    /// At once, and whatever was said so far is forgotten.
    public mutating func close() {
        (isOpen, text, finishing, acted, isLast) = (false, "", nil, nil, false)
    }

    /// They have said everything, and the microphone is closed.
    public mutating func release(at now: Time) -> [Effect] {
        guard isOpen, !isLast else { return [] }
        isLast = true
        guard takesSound, !text.isEmpty || finishing != nil || loud.map({ $0 >= began }) ?? false else { close(); return [.close(nil)] }
        return finish(now)
    }

    // MARK: What happens

    /// A task runs or not. While one does, "stop" and "pause" act at once and listening does not end by itself.
    public mutating func work(_ isWorking: Bool, at now: Time) {
        if self.isWorking, !isWorking { idle = now }
        self.isWorking = isWorking
    }

    public mutating func hear(isLoud: Bool, at now: Time) {
        sound = now
        if isLoud, takesSound { loud = now }
    }

    public mutating func hear(_ transcript: Transcript, at now: Time) -> [Effect] {
        guard takesSound else { return [] }
        let new = ScreenText.clean(transcript.text)
        if transcript.isFinal { return end(new.isEmpty ? text : new, now) }
        guard !new.isEmpty, new != text else { return [] }
        (text, changed, idle) = (new, now, now)
        return act(on: new)
    }

    /// We begin or end to speak. Whatever is heard meanwhile is not the person, or cannot be told apart from us.
    public mutating func speak(_ speaks: Bool, at now: Time) -> [Effect] {
        guard speaks != isSpeaking else { return [] }
        isSpeaking = speaks
        guard speaks else { deafUntil = now + timing.echo; return [] }
        defer { (text, finishing, acted, deafUntil) = ("", nil, nil, nil) }
        guard isOpen else { return [] }
        return isLast ? { close(); return [.drop, .close(nil)] }() : [.drop]
    }

    /// We do not talk over the person.
    public func maySpeak(at now: Time) -> Bool { !isOpen || text.isEmpty && finishing == nil && loud.map { now - $0 >= timing.settled } ?? true }

    /// Called often, because most of this is about nothing happening.
    public mutating func tick(at now: Time) -> [Effect] {
        if let until = deafUntil, now >= until {
            deafUntil = nil
            return isOpen ? begin(now) : []
        }
        guard isOpen else { return [] }
        if !isLast, now - sound >= timing.silent { close(); return [.close(.silent)] }
        guard takesSound else { return [] }
        if let finishing { return now - finishing >= timing.final ? end(text, now) : [] }
        guard text.isEmpty else { return isOver(now) ? finish(now) : [] }
        if !isWorking, now - max(idle, loud ?? idle) >= timing.idle || now - idle >= timing.idleInNoise { close(); return [.close(nil)] }
        return []
    }

    // MARK: A sentence

    private mutating func begin(_ now: Time) -> [Effect] {
        (text, finishing, acted, began, changed, idle) = ("", nil, nil, now, now, now)
        return [.listen]
    }

    private static let unfinished: Set<String> = ["and", "or", "then", "the", "a", "an", "to", "in", "on", "of", "for", "with", "from", "my", "um", "uh"]

    private func isOver(_ now: Time) -> Bool {
        let last = text.split(separator: " ").last?.lowercased() ?? ""
        let pause = Self.unfinished.contains(last) && !SpokenControl.isAlone(text) ? timing.unfinished : timing.pause
        let quiet = now - (loud ?? began), still = now - changed
        return quiet >= pause && still >= timing.settled || still >= max(pause, timing.noisy)
    }

    private mutating func finish(_ now: Time) -> [Effect] {
        guard finishing == nil else { return [] }
        finishing = now
        return [.finish]
    }

    /// Once for each of the two in a sentence, and "stop" also after "wait".
    private mutating func act(on text: String) -> [Effect] {
        guard isWorking, let control = SpokenControl(text), acted != .stop, control != acted else { return [] }
        acted = control
        return [.control(control)]
    }

    private mutating func end(_ text: String, _ now: Time) -> [Effect] {
        var effects = act(on: text)
        // Whoever says "stop, stop, no!" wants nothing new. After "wait" the rest counts: "wait, the second one".
        let isMeant = switch acted {
        case .stop: false
        case .pause: !SpokenControl.isAlone(text)
        case nil: SpokenControl(text) != .stop || !SpokenControl.isAlone(text)
        }
        if !text.isEmpty, isMeant { effects.append(.instruct(text)) }
        // A transcriber that gives up at once every time would be started forever.
        failures = text.isEmpty && finishing == nil && now - began < .seconds(1) ? failures + 1 : 0
        if isLast || failures >= 3 {
            close()
            return effects + [.close(failures >= 3 ? .failed("speech cannot be turned into text at the moment") : nil)]
        }
        return effects + begin(now)
    }
}
