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
    /// A sentence was lost, and listening goes on.
    case missed(VoiceProblem)
    /// Nothing listens any more, and nothing follows.
    case closed(VoiceProblem?)
}

/// Puts microphone, transcriber and speaker together, and does what `Turn` says. Nothing in here waits for any of them:
/// each runs in a task of its own, and to close is to stop reading.
///
/// A sentence that is over waits for its last word by itself (`Pending`), up to seconds with a service. Meanwhile the next one is
/// heard already, also with a new opening: "stop" may be in it. What was said comes out in the order it was said.
public actor Listener {
    /// A sentence whose sound has ended.
    private struct Pending {
        var number: Int, opening: Int, turn: Turn
        var scribe: Task<Void, Never>? = nil
        /// What followed from it. It waits for the sentences before.
        var results: [Turn.Effect] = [], isOver = false
        /// The microphone closed with it, so nothing more comes from its opening.
        var isLast: Bool, out: @Sendable (VoiceEvent?) -> Void
    }

    private let parts: VoiceParts
    private let time: @Sendable () -> Duration
    private nonisolated let isWorking = Atomic(false)
    private var turn: Turn, loudness = Loudness()
    /// Counts up with every opening, so that nothing from an earlier one is heard late.
    private var opening = 0, closed = 0, sentence = 0
    private var out: (@Sendable (VoiceEvent?) -> Void)?
    private var pending: [Pending] = []
    private var mode = Turn.Mode.open, loader: Task<Void, any Error>?
    /// They have let go of the key. What was said before is still on its way from the microphone.
    private var released: Duration?
    /// The last piece of sound was a voice. Many let go of the key while they still say the last word.
    private var isSpeaking = false
    /// So long the microphone stays open for that. Whoever is silent waits for nothing.
    static let tail = Duration.milliseconds(250)
    private var lookout: Task<Void, Never>?, goesTo: String?
    private var microphone: Task<Void, Never>?, ticker: Task<Void, Never>?, scribe: Task<Void, Never>?
    private var sound: AsyncStream<Sound>.Continuation?
    private var voice: Task<Void, Never>?, utterance = 0, next: String?
    private var level = 0.0, isHeard = false, shown: SessionState.Hearing?, shownAt = Duration.zero

    /// `time` is any clock that only goes forward. A test has one of its own, so that a busy machine ends no sentence.
    public init(_ parts: VoiceParts, timing: Turn.Timing = Turn.Timing(), time: @escaping @Sendable () -> Duration = Listener.uptime) {
        self.parts = parts
        self.time = time
        turn = Turn(timing)
    }

    deinit {
        for task in [microphone, ticker, scribe, lookout, voice] + pending.map(\.scribe) { task?.cancel() }
        loader?.cancel()
    }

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
        let opens = open(id, mode) { event in
            if let event { out.yield(event) }
            switch event { case nil, .closed: out.finish(); default: break }
        }
        if !opens { out.finish() }
        return events
    }

    /// The same for somebody who has one ear for all openings, so that their events stay in order. `closed` is the last of each,
    /// or nil when somebody else closed it.
    /// A sentence of the opening before that waits for its last word still gets it.
    @discardableResult public func open(_ id: Int, _ mode: Turn.Mode, _ out: @escaping @Sendable (VoiceEvent?) -> Void) -> Bool {
        guard id > closed, id > opening else { return false }
        if released != nil { release(opening) }
        abandon()
        (opening, self.mode, self.out) = (id, mode, out)
        hush()
        microphone = Task { [weak self, parts] in
            do {
                try await parts.prepare()
                guard await self?.begin(id, goesTo: parts.receiver()) ?? false else { return }
                for try await sound in parts.source.listen(mode) { await self?.hear(sound, id) }
                if !Task.isCancelled { await self?.release(id) }
            } catch { await self?.fail(error, id) }
        }
        return true
    }

    /// Everything up to this opening: the microphone, all sentences and our own voice. Nothing is heard after this.
    public func close(upTo id: Int) {
        closed = max(closed, id)
        let gone = pending.filter { $0.opening <= id }
        pending.removeAll { $0.opening <= id }
        for old in gone {
            old.scribe?.cancel()
            if old.isLast { old.out(nil) }
        }
        guard opening <= id else { return }
        hush()
        abandon()
    }

    /// Without a word to whoever listens to it.
    private func abandon() {
        let out = out
        self.out = nil
        end()
        out?(nil)
    }

    /// The person has said everything. The microphone closes with the piece of sound that reaches up to now, since
    /// their last word is in it.
    public func finish(_ id: Int) {
        guard isOpen(id), turn.isOpen, turn.takesSound else { return release(id) }
        if released == nil { released = now }
    }

    /// It stays open for longer or shorter than was said when it was opened.
    public func change(_ id: Int, to mode: Turn.Mode) {
        guard isOpen(id), mode != self.mode else { return }
        let old = self.mode
        self.mode = mode
        if mode == .held { hush() } // whoever takes the key wants to be heard
        carryOut(turn.change(to: mode, at: now))
        // A microphone that stays open has to keep the loudspeaker out, which is another way to open it.
        if mode == .open, old != .open, microphone != nil, turn.isOpen {
            microphone?.cancel()
            microphone = Task { [weak self, parts] in
                do {
                    for try await sound in parts.source.listen(mode) { await self?.hear(sound, id) }
                    if !Task.isCancelled { await self?.release(id) }
                } catch { await self?.fail(error, id) }
            }
        }
        show()
    }

    private func isOpen(_ id: Int) -> Bool { id == opening && id > closed && out != nil }

    private func begin(_ id: Int, goesTo: String?) -> Bool {
        guard isOpen(id) else { return false }
        self.goesTo = goesTo
        (loudness, level, isHeard, isSpeaking, shown) = (Loudness(), 0, false, false, nil)
        loader = Task { [weak self, parts] in
            try await parts.load()
            await self?.ready(id)
        }
        carryOut(turn.open(mode, isReady: false, at: now))
        lookout = Task { [weak self, parts] in
            repeat {
                // They can agree to a service, or take that back, while it listens.
                await self?.passes(to: parts.receiver(), id)
            } while (try? await Task.sleep(for: .milliseconds(100))) != nil
        }
        if ticker == nil {
            ticker = Task { [weak self] in
                while (try? await Task.sleep(for: .milliseconds(50))) != nil, await self?.tick() ?? false {}
            }
        }
        return true
    }

    /// The microphone and the sentence that is being spoken. Those that wait for their last word go on.
    private func end(_ last: VoiceEvent? = nil) {
        for task in [microphone, scribe, lookout] { task?.cancel() }
        if pending.isEmpty { loader?.cancel() } // they need the model too
        (microphone, scribe, lookout, loader, released) = (nil, nil, nil, nil, nil)
        sound?.finish()
        sound = nil
        sentence += 1
        turn.close()
        guard let out else { return }
        self.out = nil
        guard let last else { return }
        if pending.contains(where: { $0.opening == opening }), case .closed(let problem) = last {
            // Its earlier sentences come first. Meanwhile nobody shall think that it still listens.
            out(.understanding(""))
            pending.append(Pending(number: sentence, opening: opening, turn: turn, results: [.close(problem)], isOver: true, isLast: true, out: out))
        } else { out(last) }
    }

    private func release(_ id: Int) {
        guard isOpen(id) else { return }
        guard turn.isOpen else { // before it had begun, perhaps because macOS was asking
            if mode == .held { Task.detached { [parts] in await parts.warmUp() } }
            return end(.closed(mode == .held ? .notReady : nil))
        }
        released = nil
        carryOut(turn.release(at: now))
    }

    private func passes(to name: String?, _ id: Int) {
        guard isOpen(id), goesTo != name else { return }
        goesTo = name
        show()
    }

    private func ready(_ id: Int) {
        for i in pending.indices where pending[i].opening == id { pending[i].turn.ready(at: now) }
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
        // This Mac cannot take out what it plays. A video would then give orders for as long as it runs, so it is one sentence for
        // each press (S-23).
        if mode == .open, !new.isClean { change(id, to: .once) }
        let (level, isLoud) = loudness.hear(new)
        turn.hear(isLoud: isLoud, at: now)
        if turn.takesSound {
            self.level = max(self.level, level) // a short sound between two updates is seen too
            sound?.yield(new)
        } else { self.level = 0 }
        isHeard = true
        isSpeaking = isLoud
        if let released, new.end ?? now >= released + (isLoud ? Self.tail : .zero) { release(id) } else { show() }
    }

    /// False when there is nothing left to watch.
    private func tick() -> Bool {
        let works = isWorking.load(ordering: .relaxed)
        for number in pending.filter({ !$0.isOver }).map(\.number) { change(number) { $0.work(works, at: now); return $0.tick(at: now) } }
        if out != nil {
            turn.work(works, at: now)
            if let released, now - released >= .milliseconds(150) + (isSpeaking ? Self.tail : .zero) { release(opening) }
            carryOut(turn.tick(at: now))
            show()
        }
        guard out != nil || !pending.isEmpty else { ticker = nil; return false }
        return true
    }

    private func heard(_ transcript: Transcript, _ number: Int) {
        let works = isWorking.load(ordering: .relaxed)
        guard number == sentence, out != nil else { return change(number) { $0.work(works, at: now); return $0.hear(transcript, at: now) } }
        turn.work(works, at: now)
        carryOut(turn.hear(transcript, at: now))
        show()
    }

    private func show() {
        guard isHeard, let out, turn.isOpen else { return }
        let new = SessionState.Hearing(text: turn.text, level: level, mode: turn.mode, isReady: turn.isReady, goesTo: goesTo)
        // Only the level alone may wait for its turn.
        if var old = shown, now - shownAt < .milliseconds(70) {
            old.level = level
            if new == old { return }
        }
        defer { (shown, shownAt, level) = (new, now, 0) }
        guard new != shown else { return }
        out(.hearing(new))
    }

    private func carryOut(_ effects: [Turn.Effect]) {
        for effect in effects {
            switch effect {
            case .listen: listen()
            case .finish: finish()
            case .drop:
                scribe?.cancel()
                sound?.finish()
                (scribe, sound) = (nil, nil)
                sentence += 1
            case .control(let control): out?(.control(control))
            // Ended by the transcriber itself. After those that wait, if there are any.
            case .instruct, .answer:
                guard let out else { break }
                pending.append(Pending(number: -1, opening: opening, turn: turn, results: [effect], isOver: true, isLast: false, out: out))
                deliver()
            case .close(let problem): end(.closed(problem))
            }
        }
    }

    /// The sentence is over. Its last word is awaited beside the next one, or after the microphone.
    private func finish() {
        guard let out else { return }
        sound?.finish()
        // One sentence was wanted, or the key came up: that was all.
        let isLast = turn.isLast || turn.mode == .once
        pending.append(Pending(number: sentence, opening: opening, turn: turn.split(), scribe: scribe, isLast: isLast, out: out))
        (sound, scribe) = (nil, nil)
        if isLast {
            let text = turn.text
            self.out = nil
            end()
            out(.understanding(text))
        } else { carryOut(turn.next(at: now)) }
    }

    private func listen() {
        scribe?.cancel()
        sentence += 1
        let (stream, sound) = AsyncStream.makeStream(of: Sound.self)
        self.sound = sound
        scribe = Task { [weak self, transcriber = parts.transcriber, loader, sentence] in
            do {
                try await loader?.value
                for try await transcript in transcriber.transcribe(stream) { await self?.heard(transcript, sentence) }
                await self?.brokeOff(sentence)
            } catch { await self?.fail(error, of: sentence) }
        }
    }

    private func brokeOff(_ number: Int) {
        if number == sentence, out != nil { carryOut(turn.breakOff(at: now)) } else { change(number) { $0.breakOff(at: now) } }
    }

    private func fail(_ error: any Error, of number: Int) {
        if number == sentence, out != nil { return fail(error, opening) }
        guard !(error is CancellationError) else { return }
        change(number) { $0.close(); return [.close(error as? VoiceProblem ?? .failed("\(error)"))] }
    }

    // MARK: Sentences that wait for their last word

    private func change(_ number: Int, _ change: (inout Turn) -> [Turn.Effect]) {
        guard let i = pending.firstIndex(where: { $0.number == number && !$0.isOver }) else { return }
        for effect in change(&pending[i].turn) {
            switch effect {
            case .control(let control): pending[i].out(.control(control)) // at once, whatever else waits
            case .instruct, .answer: pending[i].results.append(effect)
            case .close:
                pending[i].results.append(effect)
                pending[i].isOver = true
            case .listen, .finish, .drop: break
            }
        }
        deliver()
    }

    private func deliver() {
        while let first = pending.first, first.isOver {
            pending.removeFirst()
            for effect in first.results {
                switch effect {
                case .instruct(let text): first.out(.said(text))
                case .answer(let answer):
                    first.out(.answered(answer.text))
                    // Not while the person speaks: they can read it.
                    if let sound = answer.sound, maySpeak { talk { _ = await $0.play(sound) } }
                case .close(let problem):
                    if first.isLast { first.out(.closed(problem)) } else if let problem, problem != .nothingHeard { first.out(.missed(problem)) }
                default: break
                }
            }
        }
    }

    // MARK: Speaking

    private var maySpeak: Bool { turn.maySpeak(at: now) && released == nil }

    /// Not while the person speaks: they can read it. `waits`: after what is being said, unless something newer waits by then.
    /// Otherwise it is more important than that, and cuts it off.
    public func speak(_ text: String, waits: Bool = false) {
        guard !text.isEmpty, maySpeak else { return }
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
