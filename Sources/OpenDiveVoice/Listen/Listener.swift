import OpenDiveCore
import Synchronization

public enum VoiceEvent: Sendable, Hashable {
    /// The microphone is open. Comes with every change of the text, and otherwise at most 15 times a second.
    case hearing(SessionState.Hearing)
    /// A sentence is over.
    case said(String)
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
    private var microphone: Task<Void, Never>?, ticker: Task<Void, Never>?, scribe: Task<Void, Never>?
    private var sound: AsyncStream<Sound>.Continuation?
    /// What was said while the last word on the sentence before was awaited.
    private var early: [Sound] = []
    private var voice: Task<Void, Never>?, utterance = 0
    private var level = 0.0, isHeard = false, shown: SessionState.Hearing?, shownAt = Duration.zero

    /// `time` is any clock that only goes forward. A test has one of its own, so that a busy machine ends no sentence.
    public init(_ parts: VoiceParts, timing: Turn.Timing = Turn.Timing(), time: @escaping @Sendable () -> Duration = Listener.uptime) {
        self.parts = parts
        self.time = time
        turn = Turn(timing)
    }

    deinit { for task in [microphone, ticker, scribe, voice] { task?.cancel() } }

    private static let start = ContinuousClock.now
    public static let uptime: @Sendable () -> Duration = { ContinuousClock.now - start }
    private var now: Duration { time() }

    /// Told from anywhere and at once: whether a task runs that could be stopped.
    public nonisolated func work(_ isWorking: Bool) { self.isWorking.store(isWorking, ordering: .relaxed) }

    // MARK: Opening and closing

    /// Whoever opens gives a number that goes up. One that was already closed does not open: the person was faster.
    public func open(_ id: Int) -> AsyncStream<VoiceEvent> {
        let (events, out) = AsyncStream.makeStream(of: VoiceEvent.self)
        guard id > closed, id > opening else { out.finish(); return events }
        end()
        opening = id
        self.out = out
        if voice != nil { hush() }
        microphone = Task { [weak self, parts] in
            do {
                try await parts.prepare()
                guard await self?.begin(id) ?? false else { return }
                for try await sound in parts.source.listen() { await self?.hear(sound, id) }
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

    /// The person has said everything.
    public func finish(_ id: Int) { release(id) }

    private func isOpen(_ id: Int) -> Bool { id == opening && id > closed && out != nil }

    private func begin(_ id: Int) -> Bool {
        guard isOpen(id) else { return false }
        (loudness, level, isHeard, shown) = (Loudness(), 0, false, nil)
        carryOut(turn.open(at: now))
        ticker = Task { [weak self] in
            while (try? await Task.sleep(for: .milliseconds(50))) != nil, await self?.tick(id) ?? false {}
        }
        return true
    }

    private func end(_ last: VoiceEvent? = nil) {
        for task in [microphone, ticker, scribe] { task?.cancel() }
        (microphone, ticker, scribe) = (nil, nil, nil)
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
        guard turn.isOpen else { return end(.closed(nil)) } // before it had begun
        microphone?.cancel()
        carryOut(turn.release(at: now))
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
        show()
    }

    private func tick(_ id: Int) -> Bool {
        guard isOpen(id) else { return false }
        turn.work(isWorking.load(ordering: .relaxed), at: now)
        carryOut(turn.tick(at: now))
        show()
        return isOpen(id)
    }

    private func heard(_ transcript: Transcript, _ number: Int) {
        guard number == sentence else { return }
        turn.work(isWorking.load(ordering: .relaxed), at: now)
        carryOut(turn.hear(transcript, at: now))
        show()
    }

    private func show() {
        guard isHeard, out != nil, turn.isOpen else { return }
        let new = SessionState.Hearing(text: turn.text, level: level)
        guard new.text != shown?.text || now - shownAt >= .milliseconds(70) else { return }
        defer { (shown, shownAt, level) = (new, now, 0) }
        guard new != shown else { return }
        out?.yield(.hearing(new))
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
            case .control(let control): out?.yield(.control(control))
            case .close(let problem): end(.closed(problem))
            }
        }
    }

    private func listen() {
        scribe?.cancel()
        sentence += 1
        let (stream, sound) = AsyncStream.makeStream(of: Sound.self)
        for sound_ in early { sound.yield(sound_) }
        (self.sound, early) = (sound, [])
        scribe = Task { [weak self, transcriber = parts.transcriber, sentence, opening] in
            do {
                for try await transcript in transcriber.transcribe(stream) { await self?.heard(transcript, sentence) }
                // Ended without a last word: what was understood is all there is.
                await self?.heard(Transcript("", isFinal: true), sentence)
            } catch { await self?.fail(error, of: sentence, opening) }
        }
    }

    private func fail(_ error: any Error, of number: Int, _ id: Int) { if number == sentence { fail(error, id) } }

    // MARK: Speaking

    /// Not while the person speaks: they can read it.
    public func speak(_ text: String) {
        guard !text.isEmpty, turn.maySpeak(at: now) else { return }
        voice?.cancel()
        utterance += 1
        carryOut(turn.speak(true, at: now))
        voice = Task { [weak self, speaker = parts.speaker, utterance] in
            await speaker.speak(text)
            await self?.spoken(utterance)
        }
    }

    private func spoken(_ number: Int) { if number == utterance { hush() } }

    private func hush() {
        voice?.cancel()
        voice = nil
        utterance += 1
        carryOut(turn.speak(false, at: now))
    }
}
