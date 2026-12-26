import Foundation
import OpenDiveCore
import Synchronization

public enum VoiceEvent: Sendable, Hashable {
    /// The microphone is open. Comes with every change of the text, and otherwise at most 15 times a second.
    case hearing(SessionState.Hearing)
    /// The microphone is closed, and this is understood so far. The sentence follows in a moment, if there was one.
    case understanding(String)
    /// A sentence is over.
    case said(String)
    /// A service has answered instead. It is being said aloud, if there is sound with it.
    case answered(String)
    case control(SpokenControl)
    /// Nothing listens any more, and nothing follows.
    case closed(VoiceProblem?)
}

/// Puts microphone, transcriber and speaker together, and does what `Turn` says. Nothing in here waits for any of them:
/// each runs in a task of its own, and to close is to stop reading.
public actor Listener {
    private let parts: VoiceParts
    private let time: @Sendable () -> Duration
    private nonisolated let isWorking = Atomic(false)
    private var turn: Turn, loudness = Loudness()
    /// Counts up with every opening, so that nothing from an earlier one is heard late.
    private var opening = 0, closed = 0, sentence = 0
    private var out: AsyncStream<VoiceEvent>.Continuation?
    private var mode = Turn.Mode.open, loader: Task<Void, any Error>?
    /// They have let go of the key. What was said before is still on its way from the microphone.
    private var released: Duration?
    private var lookout: Task<Void, Never>?, goesTo: String?
    private var microphone: Task<Void, Never>?, ticker: Task<Void, Never>?, scribe: Task<Void, Never>?
    private var sound: AsyncStream<Sound>.Continuation?
    /// What was said while the last word on the sentence before was awaited.
    private var early: [Sound] = []
    private var voice: Task<Void, Never>?, utterance = 0, next: String?
    private var level = 0.0, isHeard = false, shown: VoiceEvent?, shownAt = Duration.zero

    /// `time` is any clock that only goes forward. A test has one of its own, so that a busy machine ends no sentence.
    public init(_ parts: VoiceParts, timing: Turn.Timing = Turn.Timing(), time: @escaping @Sendable () -> Duration = Listener.uptime) {
        self.parts = parts
        self.time = time
        turn = Turn(timing)
    }

    deinit { for task in [microphone, ticker, scribe, lookout, voice] { task?.cancel() } }

    private static let start = ContinuousClock.now
    public static let uptime: @Sendable () -> Duration = { ContinuousClock.now - start }
    private var now: Duration { time() }

    /// Told from anywhere and at once: whether a task runs that could be stopped.
    public nonisolated func work(_ isWorking: Bool) { self.isWorking.store(isWorking, ordering: .relaxed) }

    /// Makes ready what the first sentence needs, so that nobody waits for it.
    public nonisolated func warmUp() async { await parts.warmUp() }

    // MARK: Opening and closing

    /// Whoever opens gives a number that goes up. One that was already closed does not open: the person was faster.
    public func open(_ id: Int, _ mode: Turn.Mode = .open) -> AsyncStream<VoiceEvent> {
        let (events, out) = AsyncStream.makeStream(of: VoiceEvent.self)
        guard id > closed, id > opening else { out.finish(); return events }
        end()
        (opening, self.mode, self.out) = (id, mode, out)
        if voice != nil { hush() }
        microphone = Task { [weak self, parts] in
            do {
                try await parts.prepare()
                guard await self?.begin(id, goesTo: parts.receiver()) ?? false else { return }
                for try await sound in parts.source.listen(mode) { await self?.hear(sound, id) }
                await self?.release(id)
            } catch { await self?.fail(error, id) }
        }
        return events
    }

    /// Everything up to this opening: the microphone, the sentence and our own voice. Nothing is heard after this.
    public func close(upTo id: Int) {
        closed = max(closed, id)
        guard opening <= id else { return }
        hush()
        end()
    }

    /// The person has said everything. The microphone closes with the piece of sound that reaches up to now, since
    /// their last word is in it.
    public func finish(_ id: Int) {
        guard isOpen(id), turn.isOpen, turn.takesSound, !turn.isLast else { return release(id) }
        if released == nil { released = now }
    }

    /// It stays open for longer or shorter than was said when it was opened.
    public func change(_ id: Int, to mode: Turn.Mode) {
        guard isOpen(id) else { return }
        self.mode = mode
        if mode == .held { hush() } // whoever takes the key wants to be heard
        turn.change(to: mode, at: now)
        show()
    }

    private func isOpen(_ id: Int) -> Bool { id == opening && id > closed && out != nil }

    private func begin(_ id: Int, goesTo: String?) -> Bool {
        guard isOpen(id) else { return false }
        self.goesTo = goesTo
        (loudness, level, isHeard, shown) = (Loudness(), 0, false, nil)
        loader = Task { [weak self, parts] in
            try await parts.load()
            await self?.ready(id)
        }
        carryOut(turn.open(mode, isReady: false, isAlone: nil, at: now))
        lookout = Task { [weak self, parts] in
            repeat { await self?.others(play: parts.othersPlay(), id) } while (try? await Task.sleep(for: .milliseconds(100))) != nil
        }
        ticker = Task { [weak self] in
            while (try? await Task.sleep(for: .milliseconds(50))) != nil, await self?.tick(id) ?? false {}
        }
        return true
    }

    private func end(_ last: VoiceEvent? = nil) {
        for task in [microphone, ticker, scribe, lookout] { task?.cancel() }
        loader?.cancel()
        (microphone, ticker, scribe, lookout, loader, released) = (nil, nil, nil, nil, nil, nil)
        sound?.finish()
        (sound, early) = (nil, [])
        sentence += 1
        turn.close()
        if let last { out?.yield(last) }
        out?.finish()
        out = nil
    }

    private func release(_ id: Int) {
        guard isOpen(id) else { return }
        guard turn.isOpen else { // before it had begun, perhaps because macOS was asking
            if mode == .held { Task.detached { [parts] in await parts.warmUp() } }
            return end(.closed(mode == .held ? .notReady : nil))
        }
        microphone?.cancel()
        released = nil
        carryOut(turn.release(at: now))
        show()
    }

    private func others(play: Bool, _ id: Int) {
        guard isOpen(id) else { return }
        turn.others(play: play, at: now)
        show()
    }

    private func ready(_ id: Int) {
        guard isOpen(id) else { return }
        turn.ready(at: now)
        show()
    }

    private func fail(_ error: any Error, _ id: Int) {
        guard isOpen(id), !(error is CancellationError) else { return }
        end(.closed(error as? VoiceProblem ?? .failed("\(error)")))
    }

    // MARK: Hearing

    private func hear(_ new: Sound, _ id: Int) {
        guard isOpen(id) else { return }
        let (level, isLoud) = loudness.hear(new)
        turn.hear(isLoud: isLoud, at: now)
        if !turn.takesSound { (self.level, early) = (0, []) } else {
            self.level = max(self.level, level) // a short sound between two updates is seen too
            if let sound { sound.yield(new) } else { early.append(new) }
        }
        isHeard = true
        if let released, new.end ?? now >= released { release(id) } else { show() }
    }

    private func tick(_ id: Int) -> Bool {
        guard isOpen(id) else { return false }
        turn.work(isWorking.load(ordering: .relaxed), at: now)
        if let released, now - released >= .milliseconds(150) { release(id) }
        carryOut(turn.tick(at: now))
        show()
        return isOpen(id)
    }

    private func heard(_ transcript: Transcript, _ number: Int) {
        guard number == sentence else { return }
        turn.work(isWorking.load(ordering: .relaxed), at: now)
        carryOut(turn.hear(transcript, at: now))
        show()
        reply()
    }

    private func show() {
        guard isHeard || turn.isLast, out != nil, turn.isOpen else { return }
        let hearing = SessionState.Hearing(text: turn.text, level: level, mode: turn.mode, isReady: turn.isReady, isShared: turn.isShared, goesTo: goesTo)
        let new = turn.isLast ? VoiceEvent.understanding(turn.text) : .hearing(hearing)
        // Only the level alone may wait for its turn.
        if case .hearing(var old)? = shown, now - shownAt < .milliseconds(70) {
            old.level = level
            if new == .hearing(old) { return }
        }
        defer { (shown, shownAt, level) = (new, now, 0) }
        guard new != shown else { return }
        out?.yield(new)
    }

    private func carryOut(_ effects: [Turn.Effect]) {
        for effect in effects {
            switch effect {
            case .listen: listen()
            case .finish:
                sound?.finish()
                sound = nil
            case .drop:
                scribe?.cancel()
                sound?.finish()
                (scribe, sound, early) = (nil, nil, [])
                sentence += 1
            case .instruct(let text): out?.yield(.said(text))
            case .answer(let answer):
                out?.yield(.answered(answer.text))
                if let sound = answer.sound { replies.append(sound) }
            case .control(let control): out?.yield(.control(control))
            case .close(let problem): end(.closed(problem))
            }
        }
    }

    /// Sound that came with an answer, once the sentence it belongs to is done with.
    private var replies: [Data] = []
    private func reply() {
        guard let sound = replies.popLast() else { return }
        replies = []
        talk { _ = await $0.play(sound) }
    }

    private func listen() {
        scribe?.cancel()
        sentence += 1
        let (stream, sound) = AsyncStream.makeStream(of: Sound.self)
        for sound_ in early { sound.yield(sound_) }
        (self.sound, early) = (sound, [])
        scribe = Task { [weak self, transcriber = parts.transcriber, loader, sentence, opening] in
            do {
                try await loader?.value
                for try await transcript in transcriber.transcribe(stream) { await self?.heard(transcript, sentence) }
                await self?.brokeOff(sentence)
            } catch { await self?.fail(error, of: sentence, opening) }
        }
    }

    private func brokeOff(_ number: Int) {
        if number == sentence { carryOut(turn.breakOff(at: now)) }
    }

    private func fail(_ error: any Error, of number: Int, _ id: Int) { if number == sentence { fail(error, id) } }

    // MARK: Speaking

    /// Not while the person speaks: they can read it. `waits`: after what is being said, unless something newer waits by then.
    /// Otherwise it is more important than that, and cuts it off.
    public func speak(_ text: String, waits: Bool = false) {
        guard !text.isEmpty, turn.maySpeak(at: now) else { return }
        if waits, voice != nil { next = text; return }
        next = nil
        talk { await $0.speak(text) }
    }

    private func talk(_ say: @escaping @Sendable (any Speaker) async -> Void) {
        voice?.cancel()
        utterance += 1
        carryOut(turn.speak(true, at: now))
        voice = Task { [weak self, speaker = parts.speaker, utterance] in
            await say(speaker)
            await self?.spoken(utterance)
        }
    }

    private func spoken(_ number: Int) {
        guard number == utterance else { return }
        let text = next
        hush()
        if let text { speak(text) }
    }

    /// Silent at once.
    public func hush() {
        next = nil
        guard voice != nil else { return }
        voice?.cancel()
        voice = nil
        utterance += 1
        carryOut(turn.speak(false, at: now))
    }
}
