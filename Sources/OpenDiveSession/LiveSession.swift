import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveVoice

/// The session behind the windows: takes the person's commands, runs one task at a time through `TaskRunner`, and
/// says what is going on.
///
/// Two things may never wait for anything: a stop, and the person's hand on the mouse. So nothing here blocks the actor,
/// and after every `await` it is asked again whether the task is still the one it was.
public actor LiveSession: SessionEngine, ActionHistory {
    private let parts: SessionParts, timing: SessionTiming
    private let folder: PrivateFolder, log: ActionLog
    private let grantStore = GrantStore()
    /// Sees every state in order, for tests. A viewer may skip some.
    private let onChange: @Sendable (SessionState) -> Void

    private var state = SessionState()
    private var viewers: [Int: AsyncStream<SessionState>.Continuation] = [:], nextViewer = 0
    private var job: Job?
    /// The last task that was stopped, until nothing of it can be posted any more. The next one waits for it.
    private var stopping: Task<Void, Never>?
    /// What the finished tasks have cost. Nil when one of them had no known price.
    private var settled: Double? = 0
    private var lock: SessionLock?
    private var memory = Memory()
    private var tracker = MarkTracker(), lookout: Task<Void, Never>?
    private var ignoresHandUntil = ContinuousClock.now
    private var nextRequest = 0
    /// How often the person said "forget". A task from before it leaves nothing in the memory, however late it ends.
    private var forgets = 0
    private let ears: Listener?
    /// The opening of the microphone that counts, from the moment it was asked for. Nil when nothing may be heard.
    private var listening: Int?, openings = 0
    /// Its microphone is closing or closed, and the last word is awaited. Then the key opens a new one, and the old one goes on.
    private var isClosing = false, trailing: Set<Int> = []
    /// All that is heard, in one line, so that two sentences in a row stay in order.
    private var line: AsyncStream<(opening: Int, event: VoiceEvent)>.Continuation?
    /// Set while the talk key is down: whether it found the microphone open.
    private var keyFoundOpen: Bool?
    /// When the talk key last went down.
    private var keyWentDown: ContinuousClock.Instant?
    /// Spoken sentences are carried out one after the other. A stop does not wait for them: it takes them back.
    private var spoken: Task<Void, Never>?, takenBack = 0
    private var early: EarlyStart
    /// Somebody is in the middle of a sentence, and so many sentences are heard and not carried out yet. The next step waits for both.
    private var isSpokenTo = false, unheeded = 0, attentionEnds: Task<Void, Never>?
    /// Of the sentence that is being spoken.
    private var times: SentenceTimes?
    /// What was begun because of the sentence that is being spoken.
    private var begunEarly: Job?
    /// What the driver was last told to hide.
    private var applied: Preferences?

    public init(_ parts: SessionParts) { self.init(parts, timing: SessionTiming()) }

    init(_ parts: SessionParts, timing: SessionTiming, onChange: @escaping @Sendable (SessionState) -> Void = { _ in }) {
        self.parts = parts
        self.timing = timing
        early = EarlyStart(steady: timing.steady)
        self.onChange = onChange
        folder = PrivateFolder(url: parts.folder)
        log = ActionLog(folder: folder)
        ears = parts.voice.map { Listener($0, timing: timing.voice, time: timing.voiceTime) }
    }

    deinit {
        for viewer in viewers.values { viewer.finish() }
        line?.finish()
        if let ears { Task { [openings] in await ears.close(upTo: openings) } }
    }

    // MARK: State

    public func states() async -> AsyncStream<SessionState> {
        await open()
        let (stream, out) = AsyncStream.makeStream(of: SessionState.self, bufferingPolicy: .bufferingNewest(1))
        nextViewer += 1
        let id = nextViewer
        viewers[id] = out
        out.yield(state)
        out.onTermination = { [weak self] _ in Task { await self?.leave(id) } }
        return stream
    }

    private func leave(_ id: Int) { viewers[id] = nil }

    /// All that belongs together changes together, so nobody ever sees a question without `review`.
    private func change(_ change: (inout SessionState) -> Void) {
        let old = state
        change(&state)
        guard state != old else { return }
        if state.hasTask != old.hasTask { ears?.work(state.hasTask) }
        onChange(state)
        for viewer in viewers.values { viewer.yield(state) }
    }

    /// Finds out what an earlier launch left behind.
    private func open() async {
        do { try takeControl() } catch { if job == nil { change { $0.phase = .failed(Words.sentence("\(error)")) } } }
        let preferences = await parts.preferences()
        guard lock != nil else { return }
        try? log.deleteOld(keeping: preferences.logDays)
        if job == nil { change { $0.isRecording = preferences.recordsForDebugging } }
        if preferences.voiceConsent != nil || preferences.replies != .off, let ears { Task(priority: .utility) { await ears.warmUp() } }
    }

    private func takeControl() throws {
        guard lock == nil else { return }
        lock = try SessionLock(in: folder)
        memory = Memory(from: folder)
    }

    private func current(_ id: UUID) -> Job? { job?.id == id ? job : nil }

    // MARK: Commands

    public func send(_ command: SessionCommand) async {
        switch command {
        case .submit(let text): await submit(text)
        case .showMe(let text): await say(text, showsOnly: true)
        case .enqueue(let text):
            guard let text = Self.instruction(text) else { return }
            change { $0.queue.append(.init(text: text)) }
            if job == nil { nextInQueue() }
        case .dequeue(let id): change { $0.queue.removeAll { $0.id == id } }
        case .stop:
            hush()
            deafen()
            await stop()
        case .pause: await hold(.asked)
        case .resume: await resume()
        case .answer(let id, let answer): await self.answer(id, answer)
        case .use(.voice): await listen()
        case .talk: await press()
        case .letGoOfKey: await letGoOfKey()
        case .use(.typing):
            takenBack += 1
            hush()
            deafen()
            if let job, job.isEarly { await end(job, .stopped) }
            await ears?.close(upTo: openings)
        case .finishSpeaking:
            keyFoundOpen = nil
            if let listening {
                isClosing = true
                await ears?.finish(listening)
            }
        case .erase(let id):
            tracker.erase(id)
            showMarks()
        case .forget:
            memory.forget()
            forgets += 1
            // Gone from the disk too, and not only empty.
            if lock != nil { try? folder.remove(Memory.file) }
        case .dismiss:
            change { $0.voiceProblem = nil }
            guard job == nil else { return }
            wipe()
        }
    }

    private func wipe() {
        change {
            $0.phase = $0.hearing == nil && $0.understanding == nil ? .idle : .listening
            $0.ending = nil
            $0.reply = Reply()
        }
    }

    private static func instruction(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private func submit(_ text: String, isSpoken: Bool = false, doneEarly: String? = nil) async {
        // "Pause" with nothing to pause may be about music.
        switch InstantCommand.control(text) {
        case .stop?: await stop()
        case .pause? where job != nil: await hold(.asked)
        case .resume? where job?.hold != nil || job == nil && !state.queue.isEmpty: await resume()
        default: await say(text, showsOnly: false, isSpoken: isSpoken, doneEarly: doneEarly)
        }
    }

    private func say(_ text: String, showsOnly: Bool, isSpoken: Bool = false, doneEarly: String? = nil) async {
        guard let text = Self.instruction(text) else { return }
        hush() // they have moved on
        if let job, job.isEarly { await end(job, .stopped) } // typed meanwhile, and that is what counts
        if let job, !showsOnly, Self.isNewTask(text, after: job) { await end(job, .stopped) }
        if let job { await correct(job, text, showsOnly: showsOnly, isSpoken: isSpoken) } else { start(text, showsOnly: showsOnly, isSpoken: isSpoken, doneEarly: doneEarly) }
    }

    /// "Open TextEdit" while "Open Maps" still runs, because Maps takes long, corrects nothing. Only when both are such a command
    /// and nothing else: in the middle of real work "open Mail" may well be meant for it.
    private static func isNewTask(_ text: String, after job: Job) -> Bool {
        func opens(_ text: String) -> Bool { switch InstantCommand(text) { case .app?, .site?: true; default: false } }
        return job.said.count == 1 && !job.policy.showsOnly.withLock { $0 } && opens(job.said[0]) && opens(text)
    }

    private func start(_ text: String, showsOnly: Bool = false, byPerson: Bool = true, isSpoken: Bool = false, isEarly: Bool = false, doneEarly: String? = nil) {
        let job = Job(text, showsOnly: showsOnly, ownBundleID: parts.ownBundleID)
        job.doneEarly = doneEarly
        if isEarly { begunEarly = job }
        (job.forgets, job.isByPerson, job.isSpoken, job.isEarly) = (forgets, byPerson, isSpoken, isEarly)
        self.job = job
        tracker.startTask()
        change {
            $0.phase = .working
            $0.label = "Getting ready"
            $0.instruction = text
            $0.reply = Reply()
            $0.ending = nil
            $0.question = nil
            $0.cursor = nil
            $0.marks = []
            $0.color = tracker.color
            $0.steps = 0
            $0.spent = TokenUsage()
            $0.sendingTo = nil
        }
        Task { [id = job.id] in await carryOut(id) }
    }

    /// Goes on with what was learned so far (F-09). Ends a pause and takes back a question.
    private func correct(_ job: Job, _ text: String, showsOnly: Bool, isSpoken: Bool = false) async {
        job.said.append(text)
        change { $0.instruction = text }
        let handsOff = Words.forbidsActing(text)
        if handsOff { job.policy.keepsHandsOff.withLock { $0 = true } }
        // Whatever was decided under the old rule is gone before the new one counts, if that allows more.
        let onlyShowed = job.policy.showsOnly.withLock { rule in defer { if showsOnly { rule = true } }; return rule }
        var notes = (showsOnly ? [SessionPolicy.showNote] : onlyShowed ? [SessionPolicy.doNote] : []) + (handsOff ? [SessionPolicy.handsOffNote] : [])
        if isSpoken, !job.isSpoken { job.isSpoken = true; notes.append(SpeechNote.spoken) }
        if let runner = job.runner {
            job.hearing += 1
            await job.approver?.personSpoke()
            // Only of something that is said: whoever types has the old words before them and means the new ones.
            let adds = isSpoken && !showsOnly && !onlyShowed && job.hold == nil && EarlyStart.adds(text)
            if await !(adds ? runner.add(text, notes: notes) : runner.steer(text, notes: notes)) { job.followUp = (text, showsOnly) }
            job.hearing -= 1
        } else { job.corrections.append((text, notes)) }
        guard self.job === job else { return }
        if !showsOnly { job.policy.showsOnly.withLock { $0 = false } }
        withdraw(job)
        await letGo(job)
    }

    private func stop() async {
        takenBack += 1
        if let job { await end(job, .stopped) } else { await stopping?.value }
    }

    /// Nothing is posted after this returns, whatever hangs.
    private func end(_ job: Job, _ result: TaskResult) async {
        self.job = nil // from here on nothing of this task is listened to
        change { $0.label = "Stopping" }
        parts.watcher.stop()
        let barrier = Task { [before = stopping] in
            await before?.value
            if let runner = job.runner {
                await runner.stop()
                withdraw(job)
                count(await runner.totalUsage, of: job)
            }
            finish(job, result)
        }
        stopping = barrier
        await barrier.value
    }

    private func finish(_ job: Job, _ result: TaskResult) {
        remember(job, ending: Words.ending(result))
        if var times = job.times, job.preferences.logDays > 0 {
            times.note(.ended)
            times.succeeded = if case .completed = result { true } else { false }
            try? log.add(times)
        }
        let answer: String? = if case .completed(let text) = result { text } else { nil }
        note(ActionRecord(app: "", step: "Finished", outcome: Words.ending(result), instruction: job.said.joined(separator: " / "), answer: answer, task: job.id, dollars: job.usage.dollars), for: job)
        guard self.job == nil else { return } // the next one has begun, and the state is about that
        guard !job.isEarly else {
            return change {
                $0.phase = $0.hearing == nil && $0.understanding == nil ? .idle : .listening
                ($0.label, $0.instruction, $0.question, $0.cursor, $0.sendingTo) = ("", nil, nil, nil, nil)
            }
        }
        change {
            $0.phase = .idle
            $0.label = ""
            $0.instruction = nil
            $0.ending = result
            $0.question = nil
            $0.cursor = nil
            $0.sendingTo = nil
            switch result {
            case .completed(let text): $0.reply.add(text)
            default: break
            }
            $0.reply.complete()
        }
        if job.preferences.replies != .off, let words = Words.aloud(result) { speak(words) }
    }

    /// Only after a task that went well: after a stop or a failure the person decides whether to go on.
    private func nextInQueue(byPerson: Bool = true) {
        guard job == nil, let next = state.queue.first else { return }
        change { $0.queue.removeFirst() }
        start(next.text, byPerson: byPerson)
    }

    // MARK: Voice

    /// Opens the microphone. What went before is off the bar, so that it can say that it listens.
    private func listen(isHeld: Bool = false) async {
        guard listening == nil else { return }
        openings += 1
        let mine = openings
        (listening, isClosing) = (mine, false)
        times = SentenceTimes()
        if job == nil { wipe() }
        change { ($0.input, $0.voiceProblem, $0.understanding) = (.voice, nil, nil) }
        guard let ears else { return deafen(.failed("this version has no voice")) }
        let preferences = await parts.preferences()
        guard listening == mine else { return }
        guard preferences.voiceConsent != nil else { return deafen(.notAgreed) }
        // Only to somebody they have agreed to, and only if it was not open a moment ago for a task that runs.
        if job == nil, Self.allows(preferences, preferences.model) { Task(priority: .utility) { [greet = parts.greet] in await greet(preferences.model) } }
        if line == nil {
            let (events, line) = AsyncStream.makeStream(of: (opening: Int, event: VoiceEvent).self)
            self.line = line
            Task { [weak self] in for await (opening, event) in events { await self?.heard(event, opening) } }
        }
        await ears.open(mine, isHeld ? .held : Self.mode(preferences)) { [line] in if let event = $0 { line?.yield((mine, event)) } }
        Task { [weak self, pause = timing.quietCheck] in
            repeat { try? await Task.sleep(for: pause) } while await self?.mayStillHear(mine) ?? false
        }
    }

    /// Without the key.
    private static func mode(_ preferences: Preferences) -> SessionState.Hearing.Mode { preferences.keepsListening ? .open : .once }

    /// While the key is down everything said is meant for us, also what began before.
    private func press() async {
        guard keyFoundOpen == nil else { return }
        if let listening, isClosing {
            // They have more to say, and the last word on the sentence before is still to come.
            trailing.insert(listening)
            self.listening = nil
        }
        (keyFoundOpen, keyWentDown) = (listening != nil, .now)
        // To reach for the key paused the agent, and that is all it meant.
        if let job, job.hold == .takeover, ContinuousClock.now - job.heldAt < timing.reach { job.isHeldByKey = true }
        if let listening { await ears?.change(listening, to: .held) } else { await listen(isHeld: true) }
    }

    /// A tap: listening begins without the key, or ends.
    private func letGoOfKey() async {
        guard let wasOpen = keyFoundOpen else { return }
        keyFoundOpen = nil
        guard !wasOpen else { return await send(.use(.typing)) }
        let preferences = await parts.preferences()
        if let listening { await ears?.change(listening, to: Self.mode(preferences)) }
        Task { await goOnAfterKey() } // may wait for a sentence, and closing the microphone may not wait for that
    }

    /// Nothing was said that would have ended the pause.
    private func goOnAfterKey() async {
        await spoken?.value
        guard let job, job.isHeldByKey else { return }
        job.isHeldByKey = false
        if job.hold == .takeover { await letGo(job) }
    }

    private func speak(_ words: String, waits: Bool = false) {
        if let ears { Task { await ears.speak(words, waits: waits) } }
    }
    private func hush() { if let ears { Task(priority: .high) { await ears.hush() } } }

    /// From here on nothing counts that was said. The sound system is told, and may take its time.
    /// `isClosed`: it says so itself, and may still be saying something aloud.
    private func deafen(_ problem: VoiceProblem? = nil, isClosed: Bool = false) {
        guard listening != nil || !isClosed && !trailing.isEmpty else { return }
        (listening, keyFoundOpen, isClosing) = (nil, nil, false)
        if !isClosed { trailing = [] }
        attend(false)
        change {
            ($0.input, $0.hearing, $0.understanding, $0.voiceProblem) = (.typing, nil, nil, problem)
            if $0.phase == .listening { $0.phase = .idle }
        }
        if !isClosed, let ears { Task(priority: .high) { [openings] in await ears.close(upTo: openings) } }
        if job?.isHeldByKey ?? false { Task { await goOnAfterKey() } }
    }

    /// They can take their yes back while it is open.
    private func mayStillHear(_ opening: Int) async -> Bool {
        let preferences = await parts.preferences()
        guard listening == opening else { return false }
        guard preferences.voiceConsent == nil else { return true }
        deafen(.notAgreed)
        return false
    }

    private func heard(_ event: VoiceEvent, _ opening: Int) {
        let isTrailing = trailing.contains(opening)
        guard listening == opening || isTrailing else { return }
        switch event {
        case .hearing where isTrailing, .understanding where isTrailing: break
        case .closed(let problem) where isTrailing:
            trailing.remove(opening)
            if let problem { change { $0.voiceProblem = problem } }
        case .missed(let problem):
            attend(false)
            change { $0.voiceProblem = problem }
        case .hearing(let hearing):
            if times == nil { times = SentenceTimes() } // the next one, with the microphone still open
            times?.note(.hears)
            if !hearing.text.isEmpty { times?.note(.firstWords) }
            if !hearing.text.isEmpty { attend(true) } else if isSpokenTo, attentionEnds == nil {
                // The sentence is over and its final words are still to come. When none come, it was nothing.
                attentionEnds = Task { [pause = timing.lastWords] in
                    try? await Task.sleep(for: pause)
                    if !Task.isCancelled { attend(false) }
                }
            }
            change {
                $0.hearing = hearing
                // How the last task ended stays on show until the person says something new.
                if $0.phase == .idle, $0.ending == nil || !hearing.text.isEmpty { $0.phase = .listening }
            }
            switch early.hear(hearing.text) {
            case .begin(let command): if job == nil { times?.note(.earlyStart); start(command, isSpoken: false, isEarly: true) }
            case .drop:
                times?.note(.repaired)
                if let job, job.isEarly { Task(priority: .high) { await end(job, .stopped) } }
            case .nothing: break
            }
        case .understanding(let text):
            isClosing = true
            times?.note(.closed)
            change {
                ($0.hearing, $0.understanding) = (nil, text)
                if $0.phase == .idle, $0.ending == nil || !text.isEmpty { $0.phase = .listening }
            }
        case .control(.stop): Task(priority: .high) { await stop() }
        case .control(.pause): Task(priority: .high) { await hold(.asked) }
        case .said(let text):
            // The next sentence may have begun already, so the words tell whether it was this one.
            var begun: Job?, times = self.times
            times?.note(.final)
            self.times = nil
            if let job = begunEarly, EarlyStart.command(in: text)?.lowercased() == job.said[0].lowercased() { (begun, begunEarly) = (job, nil) }
            unheeded += 1
            attend(false) // `unheeded` holds on
            spoken = Task { [before = spoken, takenBack, begun, times] in
                defer { unheeded -= 1; attend(isSpokenTo) }
                await before?.value
                await finishEarly()
                if takenBack == self.takenBack { await obey(text, doneEarly: begun.flatMap { $0.did.isEmpty ? nil : $0.said[0] }, times: times) }
            }
        case .answered(let text):
            // It answered a question, and nothing was done. A task that runs goes on.
            attend(false)
            let text = ScreenText.clean(text, limit: 600)
            if job != nil { change { $0.reply.add(text); $0.reply.breakParagraph() } } else { change { ($0.phase, $0.reply, $0.ending) = (.idle, Reply(answer: text), .completed(text)) } }
        case .closed(let problem): deafen(problem, isClosed: true)
        }
    }

    /// The next step of a task waits while somebody speaks, and until what they said has been read (ADR-0012).
    private func attend(_ isSpokenTo: Bool) {
        attentionEnds?.cancel()
        attentionEnds = nil
        self.isSpokenTo = isSpokenTo
        if let job, !job.isEarly { job.runner?.holdForWords(isSpokenTo || unheeded > 0) }
    }

    /// What was begun before the end is over before the rest begins. It is only an app that opens, so this is short, and nobody
    /// waits for it when the person has paused it or it hangs.
    private func finishEarly() async {
        let end = ContinuousClock.now + timing.early
        while let job, job.isEarly {
            if job.hold != nil || ContinuousClock.now > end { return await self.end(job, .stopped) }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// A sentence is an instruction like a typed one, except while a question is open: a no is safe to take from the air,
    /// a yes is not. For that they press the button.
    private func obey(_ text: String, doneEarly: String?, times: SentenceTimes?) async {
        if let question = job?.question {
            switch Words.answer(text) {
            case false?: return await answer(question.id, .denied)
            case true?: return
            case nil: break
            }
        }
        await submit(text, isSpoken: true, doneEarly: doneEarly)
        // It corrected a task, answered a question or was a word such as "stop": nothing of its own to measure.
        if let job, job.said == [text.trimmingCharacters(in: .whitespacesAndNewlines)], job.isSpoken, job.times == nil { job.times = times }
    }

    // MARK: Pausing

    private func hold(_ why: SessionState.Pause) async {
        guard let job else { return }
        // What the person asked for is not undone by their moving the mouse.
        if job.hold == nil || why != .takeover { (job.hold, job.heldAt) = (why, .now) }
        await align(job)
        if why == .takeover, self.job === job, job.preferences.resume == .automatic { goOnWhenQuiet(job) }
    }

    private func resume() async {
        guard let job else { return nextInQueue() }
        guard job.hold != nil else { return }
        await letGo(job)
    }

    /// Ends a pause, but never into a task that nobody could stop.
    private func letGo(_ job: Job, byPerson: Bool = true) async {
        // Going on begins with a picture, and they may have taken their yes back during the pause.
        if job.hold != nil, job.runner != nil {
            let preferences = await parts.preferences()
            guard self.job === job, job.hold != nil else { return }
            guard Self.allows(preferences, job.preferences.model) else { return await endWithoutConsent(job) }
        }
        if job.runner != nil, !parts.watcher.isWatching, !watch(job) {
            job.hold = .interrupted
            return await align(job)
        }
        parts.watcher.begin()
        if byPerson { leaveHandAlone() }
        job.hold = nil
        await align(job)
    }

    /// Brings the runner to where it should be. The state says "paused" only once nothing can be posted, and "working"
    /// before anything is. Orders to the runner go one after the other, or an early one could overtake a late one.
    private func align(_ job: Job) async {
        guard !job.isAligning else { return }
        job.isAligning = true
        defer { job.isAligning = false }
        while self.job === job, (job.hold != nil) != job.isHeld {
            if job.hold != nil {
                await job.runner?.pause()
                guard self.job === job else { return }
                job.isHeld = true
                job.requests = []
                withdraw(job)
            } else {
                job.isHeld = false
                showPhase(job)
                await job.runner?.resume()
            }
        }
        if self.job === job { showPhase(job) }
    }

    private func showPhase(_ job: Job) {
        change {
            if job.question == nil { $0.question = nil }
            $0.phase = if job.question != nil { .review } else if job.isHeld, let why = job.hold { .paused(why) } else { .working }
            if job.isHeld { $0.sendingTo = nil }
        }
    }

    /// F-11: goes on by itself when the person has let go, is still in the same app, and the last step was harmless.
    private func goOnWhenQuiet(_ job: Job) {
        guard !job.waitsForQuiet else { return }
        job.waitsForQuiet = true
        Task { [weak self, id = job.id, pause = timing.quietCheck] in
            repeat { try? await Task.sleep(for: pause) } while await self?.isStillTakenOver(id) ?? false
        }
    }

    private func mayLook(for job: Job) async -> Bool {
        let preferences = await parts.preferences()
        guard Self.allows(preferences, job.preferences.model) else { return false }
        await apply(preferences)
        return Self.allows(await parts.preferences(), job.preferences.model)
    }

    private func isStillTakenOver(_ id: UUID) async -> Bool {
        guard let job = current(id) else { return false }
        // Looks only once the hand is gone, because it is their screen now, and only while they still allow it.
        // Whether they do is asked last, so that a yes they have just taken back counts.
        if job.hold == .takeover, parts.watcher.mayResume(after: job.lastTier, sameApp: true), await mayLook(for: job), job.hold == .takeover, let app = try? await parts.driver.observe(.elements).app.bundleID,
           current(id) != nil, job.hold == .takeover, parts.watcher.mayResume(after: job.lastTier, sameApp: job.appID == nil || job.appID == app) { await letGo(job, byPerson: false) }
        guard current(id) != nil, job.hold == .takeover else { job.waitsForQuiet = false; return false }
        return true
    }

    // MARK: The person's hand

    private func leaveHandAlone() { ignoresHandUntil = .now + timing.handLeaves }

    /// False when their input cannot be seen, and then no task may run.
    private func watch(_ job: Job) -> Bool {
        parts.watcher.start { [weak self, id = job.id] signal in Task(priority: .high) { await self?.received(signal, id) } } && parts.watcher.isWatching
    }

    private func received(_ signal: TakeoverDetector.Signal, _ id: UUID) async {
        guard let job = current(id) else { return }
        switch signal {
        case .stop:
            hush()
            deafen()
            await stop()
        // While a question is open nothing happens on the desktop, and to answer it they have to move the mouse.
        case .pause where job.question != nil: return
        case .pause:
            let sees = parts.watcher.isWatching
            if sees, ContinuousClock.now < ignoresHandUntil { return }
            // The talk key itself: the news of it and this signal come in any order, and after a tap it may be up already.
            let isUp = keyFoundOpen == nil, isKey = job.hold == nil && (!isUp || keyWentDown.map { ContinuousClock.now - $0 < timing.reach } ?? false)
            if isKey { job.isHeldByKey = true }
            await hold(sees ? .takeover : .interrupted)
            if isKey, isUp { Task { await goOnAfterKey() } }
        }
    }

    // MARK: Questions

    private struct Person: Approver {
        let session: LiveSession, id: UUID
        func approve(_ request: ApprovalRequest) async -> ApprovalAnswer { await session.ask(request, id) }
    }

    /// What the runner asks. Grants answer first, and whoever keeps saying no is not asked again.
    private struct Asker: Approver {
        let session: LiveSession, id: UUID
        func approve(_ request: ApprovalRequest) async -> ApprovalAnswer { await session.decide(request, id) }
    }

    private func decide(_ request: ApprovalRequest, _ id: UUID) async -> ApprovalAnswer {
        guard let job = current(id), !job.isEarly, let approver = job.approver else { return .denied } // nobody is asked before they have finished speaking
        (job.asked, job.wentUnasked) = (request, false)
        // Read anew each time, so that a change counts from the next step on. A warning of the AI service is always asked about.
        if request.warning == nil {
            switch await parts.preferences().approvals {
            case .never: return await goAhead(id)
            case .important where !request.risk.isImportant: return await goAhead(id)
            case .important, .everything: break
            }
        }
        let answer = await approver.approve(request)
        if await approver.hasGivenUp, current(id) != nil {
            let question = "You said no three times. What would you like me to do instead?"
            change { $0.reply.add(question) }
            await end(job, .stalled("you said no three times"))
        }
        return answer
    }

    /// The answer of somebody who chose not to be asked about such a step. As with a spoken or clicked yes, not while a pause is on its way,
    /// and not when nobody could stop what follows.
    private func goAhead(_ id: UUID) async -> ApprovalAnswer {
        while current(id)?.hold != nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
        guard let job = current(id), !Task.isCancelled else { return .denied }
        guard parts.watcher.isWatching else { await hold(.interrupted); return .denied }
        job.wentUnasked = true
        return .approved(.standing)
    }

    private func ask(_ request: ApprovalRequest, _ id: UUID) async -> ApprovalAnswer {
        // A pause on its way will cancel this. Showing the question for that instant would only confuse.
        while current(id)?.hold != nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(2)) }
        guard let job = current(id), !Task.isCancelled else { return .denied }
        let question = SessionState.Question(request: request, mayRemember: Grant.Scope(request, trust: job.trust) != nil)
        let clock = Task { [weak self, wait = timing.question] in
            try await Task.sleep(for: wait)
            await self?.answer(question.id, .denied)
        }
        defer { clock.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { answer in
                guard !Task.isCancelled else { return answer.resume(returning: .denied) }
                job.question = (question.id, answer)
                change {
                    $0.phase = .review
                    $0.question = question
                }
                if job.preferences.replies != .off { speak(Words.aloud(request)) }
            }
        } onCancel: { Task { await self.withdraw(id, question.id) } }
    }

    private func answer(_ id: UUID, _ answer: ApprovalAnswer) async {
        // Not when a pause is already on its way.
        guard let job, let question = job.question, question.id == id, job.hold == nil else { return }
        leaveHandAlone()
        // Nobody could stop what follows.
        guard parts.watcher.isWatching else { return await hold(.interrupted) }
        withdraw(job, answer)
    }

    private func withdraw(_ id: UUID, _ question: UUID) {
        if let job = current(id), job.question?.id == question { withdraw(job) }
    }

    private func withdraw(_ job: Job, _ answer: ApprovalAnswer = .denied) {
        guard let question = job.question else { return }
        job.question = nil
        if self.job === job { showPhase(job) }
        question.answer.resume(returning: answer)
    }

    // MARK: A task

    private struct Begun: Sendable { var runner: TaskRunner, events: AsyncStream<RunnerEvent>, out: AsyncStream<RunnerEvent>.Continuation, notes: [String] }

    private func carryOut(_ id: UUID) async {
        do {
            // An earlier task may still be letting go of the mouse.
            await stopping?.value
            guard let begun = try await prepare(id), let job = current(id) else { return }
            let work = Task { [text = job.said[0]] in
                let result = await begun.runner.run(text, notes: begun.notes)
                begun.out.finish()
                return result
            }
            for await event in begun.events { if let job = current(id) { await handle(event, job) } }
            let result = await work.value, failure = await begun.runner.failure
            // Somebody may be saying something to it at this moment, and hears only now that it is over.
            while current(id)?.isHearing ?? false { try? await Task.sleep(for: .milliseconds(1)) }
            guard let job = current(id) else { return }
            self.job = nil
            parts.watcher.stop()
            settle(job)
            if let problem = failure.flatMap(Self.needsPerson) { return fail(job, problem) }
            finish(job, result)
            // Said when it had just ended. Otherwise the queue goes on, but only after a task that went well: after a
            // stop or a failure the person decides.
            if let next = job.followUp { start(next.text, showsOnly: next.showsOnly) } else if !job.isEarly, case .completed = result { nextInQueue(byPerson: false) }
        } catch {
            guard let job = current(id) else { return }
            self.job = nil
            parts.watcher.stop()
            fail(job, error as? Problem ?? Problem("\(error)"))
        }
    }

    /// Everything that must be true before anything is looked at or sent. Nil when the task was stopped meanwhile.
    private func prepare(_ id: UUID) async throws -> Begun? {
        do { try takeControl() } catch { throw Problem("\(error)") }
        let preferences = await parts.preferences()
        guard let job = current(id) else { return nil }
        job.preferences = preferences
        try? log.deleteOld(keeping: preferences.logDays)
        change { $0.isRecording = preferences.recordsForDebugging }

        let receiver = try Self.receiver(of: preferences.model)
        guard preferences.allows(provider: receiver.id) else {
            throw Problem("nothing on your screen is read until you agree that \(receiver.isOnThisMac ? "\(receiver.name) on this Mac" : receiver.name) may see it. You can do that in Settings")
        }
        endWhenConsentIsGone(id)
        if let cap = preferences.maxSessionDollars {
            guard let settled else { throw Problem("the spending limit cannot be kept, because the price of an earlier task is unknown. Start \(Brand.name) again, or remove the limit in Settings") }
            guard settled < cap else { throw Problem("this session has reached its spending limit of $\(String(format: "%.2f", cap)). Raise it in Settings to go on") }
        }
        // A key the provider has already turned down would only take a picture of the screen along to be turned down again.
        if let provider = Provider.named(ModelSpec(preferences.model).provider), parts.keys.isRefused(by: provider) { throw Problem("\(ModelError.badKey(provider: provider.name))") }
        let model: any ModelClient
        do { model = try parts.model(preferences.model, parts.keys, preferences.instructions) } catch { throw Problem("\(error)") }
        job.trust = model.profile.trust
        job.approver = RememberingApprover(asking: Person(session: self, id: id), store: grantStore, trust: job.trust)

        await apply(preferences)
        guard current(id) != nil else { return nil }
        guard watch(job) else {
            throw Problem("your mouse and keyboard cannot be seen at the moment, so you could not stop a task. Check that the Mac is unlocked, that no password field is active, and the permissions in Settings")
        }
        parts.watcher.begin()
        if job.isByPerson { leaveHandAlone() }

        var limits = RunLimits()
        (limits.settle, limits.settlePoll, limits.rest) = (timing.settle, timing.settlePoll, timing.rest)
        (limits.maxTurns, limits.maxActions) = (max(1, preferences.maxSteps), max(1, preferences.maxSteps))
        limits.maxDuration = timing.minute * max(1, preferences.maxMinutes)
        limits.maxDollars = [preferences.maxTaskDollars, preferences.maxSessionDollars.map { $0 - (settled ?? 0) }].compactMap(\.self).min()

        job.cap = limits.maxDollars

        let showsOnly = job.policy.showsOnly.withLock { $0 }
        let watched: any ModelClient = job.isEarly ? NoModel(profile: model.profile) : self.watched(model, for: receiver, id)
        let handsOff = job.policy.keepsHandsOff.withLock { $0 }
        let command = showsOnly || handsOff || !job.corrections.isEmpty ? nil : InstantCommand(job.said[0])
        let (events, out) = AsyncStream.makeStream(of: RunnerEvent.self)
        let runner = TaskRunner(driver: parts.driver, model: command.map { InstantModel(command: $0, model: watched) } ?? watched, policy: job.policy,
                                approver: Asker(session: self, id: id), limits: limits, firstLook: command == nil ? nil : .elements,
                                onEvent: { out.yield($0) }, relief: { [weak self] in await self?.relieve(id) }, helpers: parts.harder == nil ? 1 : 2, guide: parts.guide)
        let speech = (job.isSpoken ? [SpeechNote.spoken] : []) + (job.doneEarly.map { [SpeechNote.opened($0)] } ?? [])
        let notes = speech + [memory.note].compactMap(\.self) + (showsOnly ? [SessionPolicy.showNote] : handsOff ? [SessionPolicy.handsOffNote] : preferences.neverAsks ? [SessionPolicy.unaskedNote] : [])
        remember(job, ending: nil)
        job.runner = runner
        attend(isSpokenTo)
        // What came in while there was no runner yet.
        for correction in job.corrections { await runner.steer(correction.text, notes: correction.notes) }
        if job.isHeld {
            job.isHeld = false
            await align(job)
        }
        return current(id) == nil ? nil : Begun(runner: runner, events: events, out: out, notes: notes)
    }

    private func apply(_ preferences: Preferences) async {
        guard preferences != applied else { return }
        applied = preferences
        await parts.driver.apply(preferences)
    }

    private static func receiver(of spec: String) throws -> Provider.Receiver {
        let spec = ModelSpec(spec)
        guard let provider = Provider.named(spec.provider) else { throw Problem("\(ModelError.unknownProvider(spec.provider))") }
        return provider.receiver(model: spec.model)
    }

    private static func allows(_ preferences: Preferences, _ spec: String) -> Bool { (try? receiver(of: spec)).map { preferences.allows(provider: $0.id) } ?? false }

    /// A request can stay open for a minute, is sent again when the connection breaks, and an action can take as long. None
    /// of them ask, so the session does. During a pause nothing is looked at or sent, and going on asks by itself.
    private func endWhenConsentIsGone(_ id: UUID) {
        Task { [weak self, pause = timing.quietCheck] in
            repeat { try? await Task.sleep(for: pause) } while await self?.stillAllowed(id) ?? false
        }
    }

    private func stillAllowed(_ id: UUID) async -> Bool {
        let preferences = await parts.preferences()
        guard let job = current(id) else { return false }
        if job.hold != nil || Self.allows(preferences, job.preferences.model) { return true }
        await endWithoutConsent(job)
        return false
    }

    private func endWithoutConsent(_ job: Job) async {
        await end(job, .failed("you no longer allow \((try? Self.receiver(of: job.preferences.model))?.name ?? "this model") to see your screen"))
    }

    private func watched(_ model: any ModelClient, for receiver: Provider.Receiver, _ id: UUID) -> WatchedModel {
        WatchedModel(model: model, opens: { [weak self] in await self?.opens($0, to: receiver, id) }, closes: { [weak self] in await self?.closes($0, id) })
    }

    private func opens(_ history: [HistoryItem], to receiver: Provider.Receiver, _ id: UUID) async -> (request: Int, history: [HistoryItem])? {
        let preferences = await parts.preferences()
        await apply(preferences)
        guard let job = current(id), job.hold == nil, !Task.isCancelled else { return nil }
        guard preferences.allows(provider: receiver.id) else { // taken back while it worked
            await end(job, .failed("you no longer allow \(receiver.name) to see your screen"))
            return nil
        }
        let history = history.map { $0.hiding(by: preferences) }
        if case .observation(let screen)? = history.last(where: { if case .observation = $0 { true } else { false } }) {
            job.appID = screen.app.bundleID
            tracker.look(screen)
            showMarks()
        }
        if job.preferences.recordsForDebugging {
            job.turn += 1
            try? log.record(history, task: job.id, began: job.began, turn: job.turn)
        }
        nextRequest += 1
        job.requests.insert(nextRequest)
        change {
            $0.sendingTo = receiver.isOnThisMac ? nil : receiver.name
            // Each time: the line named the last step for as long as the model thought about the next one, so it said "Opening Safari" while
            // the page had long been read. The bar lets no line go sooner than it can be read.
            $0.label = "Thinking"
        }
        job.hasAsked = true
        job.times?.note(.asked)
        job.usageBefore = job.usage
        return (nextRequest, history)
    }

    private func closes(_ request: Int, _ id: UUID) {
        guard let job = current(id) else { return }
        job.requests.remove(request)
        if job.requests.isEmpty { change { $0.sendingTo = nil } }
    }

    private static let turnsWorthwhile = 4.0

    /// The model that goes on when the first is stuck (F-48). It gets the same screen, so it needs the same consent.
    private func relieve(_ id: UUID) -> (any ModelClient)? {
        if let job = current(id), !job.isEarly, let harder = parts.harder, !job.thinksHarder {
            job.thinksHarder = true
            // The same receiver, so nothing new has to be agreed to.
            if let receiver = try? Self.receiver(of: job.preferences.model), let model = try? harder(job.preferences.model, parts.keys, job.preferences.instructions) {
                change { $0.label = "Thinking harder" }
                return watched(model, for: receiver, id)
            }
        }
        guard let job = current(id), !job.isEarly, let spec = job.preferences.strongerModel, spec != job.preferences.model else { return nil }
        do {
            let receiver = try Self.receiver(of: spec)
            guard job.preferences.allows(provider: receiver.id) else { throw Problem("you have not agreed that \(receiver.name) may see your screen") }
            if let cap = job.cap, let spent = job.usage.dollars {
                // A model that can only look around before the money is gone helps nobody.
                let turn = TokenUsage(input: max(2000, job.usage.input - job.usageBefore.input), output: 300)
                guard let price = ModelCatalogue.dollars(turn, spec: spec) else { throw Problem("its price is unknown, and this task has a spending limit") }
                guard spent + Self.turnsWorthwhile * price < cap else { throw Problem("what is left of the spending limit is not enough for it") }
            }
            let model = try parts.model(spec, parts.keys, job.preferences.instructions)
            if model.profile.trust == .strict, job.trust != .strict {
                // "Always allow" was given to a model that is harder to fool.
                job.trust = .strict
                job.approver = RememberingApprover(asking: Person(session: self, id: id), store: grantStore, trust: .strict)
            }
            change {
                $0.label = "Trying a stronger model"
                $0.reply.remark("The model got stuck, so a stronger one goes on: \(ModelSpec(spec).model). It costs more.")
            }
            return watched(model, for: receiver, id)
        } catch {
            change { $0.reply.explain("This is harder than expected, and the stronger model cannot help: " + Words.sentence("\(error)")) }
            return nil
        }
    }

    // MARK: What happens

    private static let looking = "Looking at the screen", answering = "Writing the answer"

    /// What it said without going on to answer was a remark.
    private func keepRemark(_ job: Job) {
        let text = job.unspoken
        job.unspoken = ""
        if !text.allSatisfy(\.isWhitespace) { change { $0.reply.remark(text) } }
    }

    private func handle(_ event: RunnerEvent, _ job: Job) async {
        switch event {
        case .observing:
            (job.step, job.asked) = (nil, nil) // what a correction cut off has no outcome
            // The watcher says so itself, and four times a second. This is for one that could not.
            if job.hold == nil, job.question == nil, !parts.watcher.isWatching { return await hold(.interrupted) }
            change {
                // This may arrive after the model was already asked.
                if !job.hasAsked { $0.label = Self.looking }
                $0.reply.breakParagraph()
            }
            keepRemark(job)
            job.isAnswering = false
        case .text(let text): if !job.isAnswering { job.unspoken += text }
        case .answer(let piece):
            (job.isAnswering, job.unspoken) = (true, "")
            change {
                $0.label = Self.answering
                $0.reply.grow(piece)
            }
        case .approaching(let place): change { $0.cursor = .init(at: place.center, step: $0.steps + 1) }
        case .acting(let step):
            // What it says before it does something. The last words of a task are its ending.
            if job.preferences.replies == .full, !job.unspoken.allSatisfy(\.isWhitespace) { speak(Words.aloud(job.unspoken), waits: true) }
            keepRemark(job)
            job.step = step
            job.times?.note(.firstStep)
            job.lastTier = step.tier
            job.appID = step.app.bundleID
            change {
                $0.steps += 1
                $0.label = Words.now(step)
                if let cursor = step.cursor($0.steps) { $0.cursor = cursor }
            }
        case .outcome(let action, let outcome):
            // Without a step it was turned down before it began, perhaps after a question.
            let label = job.step?.label ?? job.asked?.targetLabel, app = job.step?.app.name ?? job.asked?.app.name ?? ""
            let words = Words.done(action, on: label)
            if outcome.worked { job.did.append(app.isEmpty ? words : "\(words) in \(ScreenText.clean(app, limit: 30))") }
            note(ActionRecord(app: app, step: words, outcome: Words.outcome(outcome) + (job.asked == nil || job.step == nil ? "" : job.wentUnasked ? ", without asking you" : ", after you agreed"),
                              instruction: job.said.joined(separator: " / "), task: job.id), for: job)
            (job.step, job.asked) = (nil, nil)
        case .show(let drawing, let screen):
            tracker.draw(drawing, on: screen)
            showMarks()
        case .usage(let usage): count(usage, of: job)
        case .rejected, .paused, .resumed, .ended: break
        }
    }

    private func count(_ usage: TokenUsage, of job: Job) {
        job.usage = usage
        if self.job === job { change { $0.spent = usage; $0.sessionDollars = settled.flatMap { a in usage.dollars.map { a + $0 } } } }
        else { settle(job) }
    }

    private func settle(_ job: Job) {
        settled = settled.flatMap { a in job.usage.dollars.map { a + $0 } }
        change { $0.sessionDollars = settled }
    }

    /// The person has to do something first. The reasons a model or driver gives are in words for them.
    private static func needsPerson(_ error: any Error) -> Problem? {
        switch error {
        case let error as ModelError:
            switch error {
            case .missingKey, .badKey, .noCredit, .budgetSpent, .needsCredit, .freeLimit(_, _, isForToday: true), .privacySettings, .modelNotFound, .regionBlocked, .unknownProvider, .insecureAddress, .plan, .unreachable(_, isLocal: true): Problem("\(error)")
            default: nil
            }
        case DriverError.permissionLost: Problem("\(error)")
        default: nil
        }
    }

    private func fail(_ job: Job, _ problem: Problem) {
        // They are still speaking. The whole sentence meets the same problem, and says so then.
        guard !job.isEarly else { return finish(job, .failed(problem.text)) }
        deafen() // nothing can go on until they have done something
        if job.preferences.replies != .off { speak(Words.aloud(problem.text)) }
        if job.runner != nil { remember(job, ending: "Failed: \(problem.text)") }
        change {
            $0.phase = .failed(problem.text)
            $0.label = ""
            $0.instruction = nil
            $0.question = nil
            $0.cursor = nil
            $0.sendingTo = nil
        }
    }

    // MARK: Memory and log

    /// Written when a task begins and when it ends, so that one the app did not survive is remembered as cut off.
    private func remember(_ job: Job, ending: String?) {
        guard job.forgets == forgets else { return }
        memory.keep(.init(id: job.id, date: job.began, said: job.said, did: job.did, ending: ending))
        try? memory.save(to: folder)
    }

    private func note(_ record: ActionRecord, for job: Job) {
        if job.preferences.logDays > 0 { try? log.add(record) }
    }

    public func records() async -> [ActionRecord] {
        // An app that is open for weeks without a task gets here too.
        try? log.deleteOld(keeping: await parts.preferences().logDays)
        return log.records()
    }
    public func clear() throws { try log.clear() }
    public func grants() async -> [Grant] { await grantStore.grants }
    public func revoke(_ id: Grant.ID) async { await grantStore.revoke(id) }

    // MARK: Marks

    private func showMarks() {
        change { ($0.marks, $0.color) = (tracker.marks, tracker.color) }
        guard lookout == nil, tracker.nextExpiry != nil else { return }
        lookout = Task { [weak self, timing] in
            var still = 0, last: [Mark] = []
            while let marks = await self?.followMarks() {
                still = marks == last ? still + 1 : 0
                last = marks
                try? await Task.sleep(for: still < timing.markChecks ? timing.markCheck : timing.markCheckAtRest)
            }
        }
    }

    /// Looks where the marked things are now, also when no task runs. Nil when there is nothing left to follow.
    private func followMarks() async -> [Mark]? {
        if tracker.needsLooks {
            let preferences = await parts.preferences()
            if Self.allows(preferences, preferences.model) {
                await apply(preferences)
                if let screen = try? await parts.driver.observe(.elements) { tracker.look(screen) }
            } else { tracker.erase(nil) }
        }
        tracker.expire()
        change { ($0.marks, $0.color) = (tracker.marks, tracker.color) }
        if tracker.nextExpiry == nil { lookout = nil }
        return lookout == nil ? nil : tracker.marks
    }
}
