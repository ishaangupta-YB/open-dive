import OpenDiveCore

/// When a sentence begins and ends, and what follows from it. A value without a clock, a microphone or a model: it is told
/// what happened and when, and answers with what to do.
///
/// Three rules hold whatever happens: one sentence is at most one instruction, nothing heard while we speak, or just after,
/// is ever one, and without a held key neither is a sentence during which another app played sound (S-23).
public struct Turn: Sendable {
    public typealias Time = Duration
    public typealias Mode = SessionState.Hearing.Mode

    public struct Timing: Sendable {
        /// A sentence is over after this much quiet. Longer when it ends with a word such as "and".
        public var pause: Duration = .milliseconds(800), unfinished: Duration = .milliseconds(1_800)
        /// But not while the transcriber still finds words. In a room that never gets quiet, that alone decides.
        public var settled: Duration = .milliseconds(500), noisy: Duration = .milliseconds(2_200)
        /// How long the transcriber may take for its last word: 30 to 250 ms, and over 1.5 s on a Mac that is busy. After this it
        /// is stuck, and what it had until then may be half of the sentence.
        public var final: Duration = .seconds(5)
        /// The room still echoes after we have spoken.
        public var echo: Duration = .milliseconds(600)
        /// Listening ends by itself when nobody has said a word for this long and no task runs, however loud the room.
        public var idle: Duration = .seconds(15), idleInNoise: Duration = .seconds(60)
        /// An open microphone gives sound all the time. If not, something is wrong with it.
        public var silent: Duration = .seconds(4)
        /// Nobody holds a key for this long. It is stuck, or something lies on it.
        public var held: Duration = .seconds(120)
        /// Who holds the key speaks at once. Only what the loudspeaker had left is kept out.
        public var heldEcho: Duration = .milliseconds(150)
        /// How long the end of a sentence may wait for the speech model.
        public var loading: Duration = .seconds(10)
        /// How long an answer about other apps holds. The sound system can hang, and then nobody knows any more.
        public var others: Duration = .seconds(2)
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
        /// The service that listens along has answered. Nothing is to be done.
        case answer(Transcript.Answer)
        case control(SpokenControl)
        /// Listening is over.
        case close(VoiceProblem?)
    }

    public private(set) var isOpen = false
    /// What was understood of the sentence so far.
    public private(set) var text = ""
    public private(set) var mode = Mode.open
    /// The person said that this is all. The microphone is closed, and nothing follows.
    public private(set) var isLast = false
    /// Whether the transcriber is there. Until then sound waits for it, and no silence means anything.
    public private(set) var isReady = true
    /// Whether another app is playing. Nil until somebody has looked, and then it counts as yes.
    private var othersPlay: Bool?, othersAt: Time?
    /// Until when the room still sounds of them, and whether this sentence may be theirs.
    private var othersUntil: Time?, isMixed = false
    private let timing: Timing
    private var isWorking = false, isSpeaking = false
    /// After our own words, until the echo is gone.
    private var deafUntil: Time?
    /// The sound of the sentence has ended, and the last word on it is awaited.
    private var finishing: Time?
    /// What this sentence has already caused.
    private var acted: SpokenControl?
    private var opened: Time = .zero, began: Time = .zero, changed: Time = .zero, loud: Time?, sound: Time = .zero, idle: Time = .zero
    private var failures = 0

    public init(_ timing: Timing = Timing()) { self.timing = timing }

    /// Whether this sentence may be another app's. It still stops and pauses, because that only holds the agent back.
    public var isShared: Bool { isMixed || othersPlay ?? true }

    /// Whether sound may reach the transcriber at all.
    public var takesSound: Bool { isOpen && !isSpeaking && deafUntil == nil }

    // MARK: What the person does

    public mutating func open(_ mode: Mode = .open, isReady: Bool = true, isAlone: Bool? = true, at now: Time) -> [Effect] {
        guard !isOpen else { return [] }
        (isOpen, isLast, loud, opened, sound, idle, failures) = (true, false, nil, now, now, now, 0)
        (self.mode, self.isReady, othersPlay, othersAt, othersUntil) = (mode, isReady, isAlone.map { !$0 }, nil, nil)
        if let until = deafUntil { deafUntil = now >= until ? nil : mode == .held ? min(until, now + timing.heldEcho) : until }
        return isSpeaking || deafUntil != nil ? [] : begin(now)
    }

    /// The key went down, or came up again at once. The sentence goes on, unless another app may have spoken it: with the key
    /// everything counts, so then it begins anew.
    @discardableResult public mutating func change(to mode: Mode, at now: Time) -> [Effect] {
        guard isOpen, !isLast, mode != self.mode else { return [] }
        let isTheirs = isShared
        (self.mode, idle, opened) = (mode, now, now)
        guard mode == .held else { return [] }
        if let until = deafUntil { deafUntil = min(until, now + timing.heldEcho) }
        return isTheirs && takesSound ? [.drop] + begin(now) : []
    }

    /// The transcriber has begun to work through what was said so far.
    public mutating func ready(at now: Time) {
        guard isOpen, !isReady else { return }
        (isReady, idle, changed) = (true, now, now)
        if finishing != nil { finishing = now }
    }

    /// Somebody has looked whether another app plays.
    public mutating func others(play: Bool, at now: Time) {
        guard isOpen else { return }
        // What was understood while nobody knew may have been theirs.
        if play || othersPlay == nil && !text.isEmpty { isMixed = true }
        if !play, othersPlay == true { othersUntil = now + timing.echo }
        (othersPlay, othersAt) = (play, now)
    }

    /// The sentence is over, and its last word is still to come: it goes on as a turn of its own, which closes with it. What is said
    /// from now on is the next sentence, and does not wait. `next` begins that one.
    public func split() -> Turn {
        var old = self
        // Whose words they were is settled by now.
        (old.isLast, old.isMixed, old.othersPlay, old.othersAt) = (true, isShared, false, nil)
        return old
    }
    public mutating func next(at now: Time) -> [Effect] { isOpen && !isSpeaking && deafUntil == nil ? begin(now) : [] }

    /// The transcriber has ended without a last word. With nothing before it that is an empty sentence, and else half of one.
    public mutating func breakOff(at now: Time) -> [Effect] {
        guard takesSound, !text.isEmpty else { return hear(Transcript("", isFinal: true), at: now) }
        let part = text
        close()
        return [.close(.cutOff(part))]
    }

    /// At once, and whatever was said so far is forgotten.
    public mutating func close() {
        (isOpen, text, finishing, acted, isLast) = (false, "", nil, nil, false)
    }

    /// They have said everything, and the microphone is closed.
    public mutating func release(at now: Time) -> [Effect] {
        guard isOpen, !isLast else { return [] }
        isLast = true
        // Who held a key meant to speak, however softly.
        guard takesSound, mode == .held || !text.isEmpty || finishing != nil || loud.map({ $0 >= began }) ?? false else { close(); return [.close(nil)] }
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
        if let answer = transcript.answer, transcript.isFinal {
            // Asked to cancel something, one model said "Got it, I'll cancel that", and nothing was cancelled. So an answer counts for
            // small talk while nothing is being done. For everything else the person's own words do.
            let heard = ScreenText.clean(answer.heard)
            return !isWorking && SpokenControl.isSmallTalk(heard) ? end("", answer, now) : end(heard, nil, now)
        }
        if transcript.isFinal { return end(new.isEmpty ? text : new, nil, now) }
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
    public func maySpeak(at now: Time) -> Bool { !isOpen || mode != .held && text.isEmpty && finishing == nil && loud.map { now - $0 >= timing.settled } ?? true }

    /// Called often, because most of this is about nothing happening.
    public mutating func tick(at now: Time) -> [Effect] {
        if let until = deafUntil, now >= until {
            deafUntil = nil
            return isOpen ? begin(now) : []
        }
        guard isOpen else { return [] }
        if let at = othersAt, now - at > timing.others { (othersPlay, othersAt, isMixed) = (nil, nil, true) }
        if !isLast, now - sound >= timing.silent { close(); return [.close(.silent)] }
        if mode == .held, !isLast, now - opened >= timing.held { close(); return [.close(.tooLong)] }
        guard takesSound else { return [] }
        guard isReady else {
            // With the key they decide how long. Without it nobody would close a microphone whose model hangs.
            if finishing.map({ now - $0 >= timing.loading }) ?? (mode != .held && now - opened >= timing.idleInNoise) { close(); return [.close(.notReady)] }
            return []
        }
        if let finishing {
            guard now - finishing >= timing.final else { return [] }
            let part = text
            close()
            return [.close(.cutOff(part))]
        }
        guard mode != .held else { return [] } // the key says when
        guard text.isEmpty else { return isOver(now) ? finish(now) : [] }
        if !isWorking || mode == .once, now - max(idle, loud ?? idle) >= timing.idle || now - idle >= timing.idleInNoise { close(); return [.close(nil)] }
        return []
    }

    // MARK: A sentence

    private mutating func begin(_ now: Time) -> [Effect] {
        (text, finishing, acted, began, changed, idle) = ("", nil, nil, now, now, now)
        isMixed = othersPlay == true || othersUntil.map { now < $0 } ?? false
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

    private mutating func end(_ text: String, _ answer: Transcript.Answer?, _ now: Time) -> [Effect] {
        var effects = act(on: text)
        // Whoever says "stop, stop, no!" wants nothing new. After "wait" the rest counts: "wait, the second one".
        let isMeant = switch acted {
        case .stop: false
        case .pause: !SpokenControl.isAlone(text)
        case nil: SpokenControl(text) != .stop || !SpokenControl.isAlone(text)
        }
        let isTheirs = mode != .held && isShared
        if !text.isEmpty, isMeant, !isTheirs { effects.append(.instruct(text)) }
        if let answer, !isTheirs, acted == nil { effects.append(.answer(answer)) }
        // A transcriber that gives up at once every time would be started forever.
        failures = text.isEmpty && answer == nil && finishing == nil && now - began < .seconds(1) ? failures + 1 : 0
        if isLast || failures >= 3 || mode == .once && (!text.isEmpty || answer != nil) {
            let problem: VoiceProblem? = failures >= 3 ? .failed("speech cannot be turned into text at the moment") : mode == .held && text.isEmpty && answer == nil ? .nothingHeard : isTheirs && isMeant && !text.isEmpty ? .shared : nil
            close()
            return effects + [.close(problem)]
        }
        return effects + begin(now)
    }
}
