import Foundation
import Synchronization

public struct RunLimits: Sendable {
    public var maxTurns = 40
    /// Steps of any kind. Nil means only `maxTurns` counts, and a turn may hold several.
    public var maxActions: Int?
    /// Ends a turn that hangs, too. Stands still during a pause and while the person is asked.
    public var maxDuration: Duration = .seconds(600)
    /// How long to wait for an action's effect to show.
    public var settle: Duration = .milliseconds(800)
    public var settlePoll: Duration = .milliseconds(25)
    /// Nil means no cap. A turn whose price is unknown ends a capped task, because the cap cannot be kept.
    public var maxDollars: Double?
    /// Consecutive steps without a visible effect before asking the person for help.
    public var maxFruitlessSteps = 4
    /// Checks that failed in a row before a stronger model is asked for: steps that did not work, impossible requests, or
    /// an end that was not accepted. Not a no from the person or the rules, and not a screen that changed too soon.
    public var checksBeforeRelief = 2
    /// Consecutive turns that begin on a screen already seen in this task. Catches going in circles and
    /// waiting forever, where every single step looks fine.
    public var maxRevisits = 6
    /// So many characters without a tool are no remark any more: it is an answer, and is shown while it arrives.
    public var remarkLength = 280
    /// How long to let a scroll or an animation come to rest before showing the screen to the model.
    public var rest: Duration = .milliseconds(400)
    /// How long a step waits while the person goes on speaking. Somebody who dictates for longer, or a radio, does not stop the work.
    public var maxWordsWait: Duration = .seconds(30)
    public init() {}
}

public enum TaskResult: Sendable, Hashable {
    case completed(String)
    case stopped
    case stalled(String)
    case limitReached(String)
    case failed(String)
}

public enum RunnerEvent: Sendable, Hashable {
    /// What is about to happen. Its label and app are words from the screen.
    public struct Step: Sendable, Hashable {
        public var action: Action
        public var label: String?
        /// Where the target is, when it has a place.
        public var at: Rect<ScreenSpace>?
        public var app: AppInfo
        public var tier: RiskTier
        public init(_ action: Action, label: String? = nil, at: Rect<ScreenSpace>? = nil, app: AppInfo, tier: RiskTier = .run) {
            self.action = action
            self.label = label
            self.at = at
            self.app = app
            self.tier = tier
        }
    }

    case observing
    /// What the model says before it does something, or the beginning of an answer nobody can tell yet.
    case text(String)
    /// The next piece of the answer. The first one repeats what this turn has said so far.
    case answer(String)
    /// The model asked for something impossible. Nothing was done.
    case rejected(String)
    /// The pointer sets off for where the next step will be. Nothing is decided yet.
    case approaching(Rect<ScreenSpace>)
    case acting(Step)
    /// To draw for the person. Targets belong to the snapshot.
    case show(Drawing, on: Snapshot)
    case outcome(Action, StepOutcome)
    case paused
    case resumed
    case usage(TokenUsage)
    case ended(TaskResult)
}

/// Runs one task: observe, let the model decide, gate, re-check, act, verify, repeat.
///
/// The turn runs in its own task so that stopping, steering and takeover all work the same way:
/// cancel the turn now, then decide what happens next.
public actor TaskRunner {
    private enum Turn { case next, done(TaskResult) }

    private let driver: any DesktopDriver
    private var model: any ModelClient
    private var relief: (@Sendable () async -> (any ModelClient)?)?
    private var helpersLeft: Int
    private let firstLook: ObservationDetail?
    /// What is good to know about an app, by its bundle ID, and which ones have been told. Off unless somebody passes it (P3B-F).
    private let guide: (@Sendable (_ bundleID: String) -> String?)?
    private var guided: Set<String> = []
    private let work = Work()
    private let witness: Witness
    private let gate: Gate
    private let deadline = Deadline()
    private let limits: RunLimits
    private let emit: @Sendable (RunnerEvent) -> Void

    private var history: [HistoryItem] = []
    private var turn: Task<Turn, any Error>?
    private var isStopped = false
    private var isPaused = false
    private var isRunning = false
    /// The result is settled, so nothing said now can reach the task.
    private var isOver = false
    /// What the person said or did since the last turn began. Kept apart so it cannot land in the
    /// middle of a turn that is still winding down.
    private var inbox: [HistoryItem] = []
    /// The last screen a model saw, and the next number that no element has had yet.
    private var lastShown: Snapshot?, nextNumber = 0
    /// The screens that the last turn scrolled away from.
    private var scrolledFrom: [Snapshot] = []
    /// The last thing that was moved before this task.
    private var movesBefore: Int?
    private var resumeSignal: CheckedContinuation<Void, Never>?
    private var hadOtherReasons = false
    private var fruitless = 0, failedChecks = 0, turns = 0, actions = 0
    private var ledger = Ledger()
    private var rounds = Rounds()
    private var seen: Set<Int> = []
    private var revisits = 0
    private var lastTurnActed = false
    /// The screen on which a step had no effect that we could see. Slow pages show it a second later.
    private var unproven: Snapshot?
    /// It said once what it would do, and did nothing.
    private var hasAnnounced = false
    /// True from the moment an action may have reached the screen until its outcome is known.
    private var isPosting = false
    private var usage = TokenUsage()

    /// - firstLook: a cheaper one, for when the first turn is decided without a model. Later ones have a picture.
    /// - relief: gives the model that goes on, with the whole history, when this one is stuck. Asked `helpers` times at most; the first of two
    ///   is the same model with more time to think. Nil keeps this one.
    public init(driver: any DesktopDriver, model: any ModelClient, policy: any ActionPolicy, approver: any Approver,
                judge: (any ActionJudge)? = nil, limits: RunLimits = RunLimits(), firstLook: ObservationDetail? = nil,
                onEvent: @escaping @Sendable (RunnerEvent) -> Void = { _ in }, relief: (@Sendable () async -> (any ModelClient)?)? = nil, helpers: Int = 1,
                guide: (@Sendable (String) -> String?)? = nil) {
        self.driver = driver
        self.model = model
        witness = Witness(driver: driver, work: work, limits: limits)
        gate = Gate(driver: driver, policy: policy, approver: approver, judge: judge, work: work, witness: witness, deadline: deadline, patience: limits.rest)
        self.limits = limits
        self.firstLook = firstLook
        self.guide = guide
        self.relief = relief
        helpersLeft = helpers
        emit = onEvent
    }

    public var transcript: [HistoryItem] { history }
    public var totalUsage: TokenUsage { usage }
    /// What ended the task with `failed`, for telling a missing key from bad luck.
    public private(set) var failure: (any Error)?

    /// `notes` are ours. The model reads them, but they give no authority: the policy counts only what the person said in this task.
    public func run(_ request: String, notes: [String] = []) async -> TaskResult {
        guard !isRunning else { return .failed("a task is already running") }
        isRunning = true
        isOver = false
        history += notes.map { .note($0) }
        history.append(.user(request))
        let result = await loop()
        // `stop` does it itself. A second time could come late, and take the mouse from the task after this one.
        if !isStopped { await driver.releaseAll() }
        isRunning = false
        emit(.ended(result))
        return result
    }

    /// Ends the task. Nothing is posted after this returns.
    public func stop() async {
        isStopped = true
        cancelTurn()
        wake()
        await driver.releaseAll()
    }

    /// The person touched the mouse or keyboard. Before the start it holds the task back. Nothing is posted after this returns.
    public func pause() async {
        guard !isOver, !isPaused, !isStopped else { return }
        isPaused = true
        cancelTurn()
        emit(.paused)
        await driver.releaseAll()
    }

    public func resume() {
        guard isPaused else { return }
        isPaused = false
        inbox.append(.note("The user took control for a while. The screen may have changed; look again."))
        emit(.resumed)
        wake()
    }

    /// A correction while working. Replaces the current plan and keeps everything learned so far.
    /// False when the task has just ended and will not hear it.
    @discardableResult
    public func steer(_ text: String, notes: [String] = []) -> Bool {
        guard !isOver, !isStopped else { return false }
        inbox += [.user(text)] + notes.map { .note($0) }
        fruitless = 0
        failedChecks = 0
        revisits = 0
        rounds.startAnew()
        cancelTurn()
        return true
    }

    /// Words that only add something (ADR-0012): the step that runs and what is planned go on, and the model reads them with the next
    /// screen. False when the task has just ended and will not hear them.
    public func add(_ text: String, notes: [String] = []) -> Bool {
        guard !isOver, !isStopped else { return false }
        inbox += [.user(text)] + notes.map { .note($0) }
        return true
    }

    /// While the person speaks the step in progress ends and the next one waits. Set without waiting for anything.
    public nonisolated func holdForWords(_ holds: Bool) { words.withLock { $0 = holds ? $0 ?? .now : nil } }
    private nonisolated let words = Mutex<ContinuousClock.Instant?>(nil)

    private func waitForWords() async throws {
        func waits() -> Bool { words.withLock { $0.map { .now - $0 < limits.maxWordsWait } ?? false } }
        guard waits() else { return }
        deadline.hold()
        defer { deadline.goOn() }
        while waits() { try await Task.sleep(for: .milliseconds(10)) }
    }

    private func cancelTurn() {
        turn?.cancel()
        work.cancelAll()
    }

    private func wake() {
        resumeSignal?.resume()
        resumeSignal = nil
    }

    // MARK: Loop

    private func loop() async -> TaskResult {
        defer { isOver = true }
        deadline.start(limits.maxDuration)
        let alarm = Task {
            try await deadline.passes()
            self.cancelTurn()
        }
        defer { alarm.cancel() }
        for _ in 0..<limits.maxTurns {
            if isStopped { return .stopped }
            // Again after waking: the hand may be back before this has had its turn.
            while isPaused, !isStopped {
                deadline.hold()
                await withCheckedContinuation { resumeSignal = $0 }
                deadline.goOn()
            }
            if isStopped { return .stopped }
            if deadline.isOver { return .limitReached("time limit") }

            let task = Task { try await self.takeTurn() }
            turn = task
            let outcome = await task.result
            turn = nil
            if isStopped { return .stopped }
            switch outcome {
            case .success(.done) where inbox.contains(where: { if case .user = $0 { true } else { false } }):
                continue // the correction arrived just as it finished
            case .success(.done(let result)): return result
            case .success(.next): continue
            case .failure(is CancellationError): continue // steered or paused
            case .failure(let error):
                // Whoever is down or refuses, another model may still do it.
                if (error as? any ModelFailure)?.mayWorkElsewhere == true, relief != nil {
                    failedChecks = max(failedChecks, limits.checksBeforeRelief)
                    let old = model
                    if await relieve(why: "The model before you could not go on.") { continue }
                    model = old
                }
                failure = error
                return .failed("\(error)")
            }
        }
        return .limitReached("step limit")
    }

    private func takeTurn() async throws -> Turn {
        emit(.observing)
        if failedChecks >= limits.checksBeforeRelief, relief != nil { _ = await relieve(why: Self.stuck) }
        if lastTurnActed { try await witness.waitUntilStill() }
        lastTurnActed = false
        let detail = (turns == 0 ? firstLook : nil) ?? .full(model.profile.imageLimits)
        var planned = try await work.run { [driver] in try await driver.observePatiently(detail) }
        // What earlier tasks moved is not of this one.
        let known = movesBefore ?? planned.moves.map(\.id).max() ?? 0
        movesBefore = known
        planned.moves.removeAll { $0.id <= known }
        planned.takeNumbers(from: lastShown, next: &nextNumber)
        planned.signs = try await work.run { [driver, planned] in await driver.signs(in: planned) }
        lastShown = planned
        if zip(scrolledFrom, scrolledFrom.dropFirst() + [planned]).contains(where: { $1.hasGap(after: $0) }) {
            inbox.append(.note("Your last scroll went too far to be sure: nothing you saw before is left, so there may be things in between that you have not seen. Scroll back by about half of it to check."))
        }
        scrolledFrom = []
        if let before = unproven, !planned.looksSame(as: before) {
            ledger.sawLateEffect()
            inbox.append(.note("Your last step showed no effect at first. Since then something has changed. The newest screen shows whether it is what you wanted."))
        }
        unproven = nil
        // Once for each app, before its first screen. By the bundle ID, which no page and no document can choose.
        if guided.insert(planned.app.bundleID).inserted, let words = guide?(planned.app.bundleID) { inbox.append(.note(words)) }
        turns += 1
        history += inbox
        inbox = []
        history.append(.observation(planned))
        var plan = Plan(screen: planned, pixels: await witness.pixels())
        revisits = seen.insert(planned.looks(with: plan.pixels)).inserted ? 0 : revisits + 1
        if revisits >= limits.maxRevisits {
            let times = revisits
            guard await relieve(why: Self.stuck) else { return .done(.stalled("going in circles: the screen has been the same \(times) times")) }
            history += inbox // it decides now, on this screen
            inbox = []
        }

        var allVerified = true
        var acted = false
        /// Something was hit that the model did not name. It has to see what that was before it may say that it is done.
        var isUnseen = false
        var looked = false
        var hasDragged = false
        var hasShown = false
        var summary: String?
        var said = "", isAnswer = false
        var record: Int?, steps: [String] = []
        events: for try await event in model.next(history) {
            try Task.checkCancellation()
            switch event {
            case .text(let s):
                history.append(.assistantText(s))
                emit(.text(s))
                said += s
                // Not when it claims something nobody saw: that is settled at the end of the turn.
                if isAnswer { emit(.answer(s)) } else if !acted, !looked, said.count >= limits.remarkLength, ledger.objection(to: said) == nil {
                    isAnswer = true
                    emit(.answer(said))
                }
            case .turn(let t):
                if let record { history[record] = .modelTurn(t) } else {
                    record = history.count
                    history.append(.modelTurn(t))
                }
            case .usage(let u):
                usage = usage + u
                emit(.usage(usage))
                if let cap = limits.maxDollars, usage.dollars.map({ $0 >= cap }) ?? true {
                    return .done(.limitReached(usage.dollars == nil ? "spending limit: this model's price is unknown" : "spending limit"))
                }
            case .look: looked = true
            case .show(let drawing):
                hasShown = true
                var trial = MarkTracker()
                if trial.draw(drawing, on: planned) { emit(.show(drawing, on: planned)) } else {
                    history.append(.note("Your drawing is not shown, because there is nothing at that place."))
                }
            case .rejected(let why):
                acted = true
                allVerified = false
                failedChecks += 1
                emit(.rejected(why))
                if let end = await stalled() { return end }
                break events
            case .action(let action, let warning):
                if let most = limits.maxActions, actions >= most { return .done(.limitReached("step limit")) }
                try await waitForWords()
                actions += 1
                acted = true
                lastTurnActed = true
                if case .drag = action { hasDragged = true }
                steps.append(action.signature(on: planned))
                let outcome: StepOutcome, isFault: Bool
                do { (outcome, isFault) = try await step(action, warning: warning, plan: &plan) } catch {
                    if isPosting { history.append(.result(action, .interrupted)) }
                    isPosting = false
                    throw error
                }
                history.append(.result(action, outcome))
                ledger.note(action, outcome)
                emit(.outcome(action, outcome))
                if outcome.worked {
                    if case .changed(let effect) = outcome { isUnseen = !effect.isCertain }
                    if case .scroll = action, let before = plan.ownChanges.last?.before { scrolledFrom.append(before) }
                    if !action.isIdle { (fruitless, failedChecks, hadOtherReasons) = (0, 0, false) }
                } else {
                    // The rest of the batch assumed this worked.
                    allVerified = false
                    if isFault { failedChecks += 1 }
                    if outcome == .unverified { unproven = plan.ownChanges.last?.before }
                    if let end = await stalled(isFault: isFault) { return end }
                    break events
                }
            case .finished(let s): summary = s
            }
        }
        // A cancelled stream just ends, which must not look like a normal finish.
        try Task.checkCancellation()

        // Words without a step are the answer, and the person has read them. To ask for them again would only change them.
        if summary == nil, !acted, !looked, case let words = said.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty {
            if hasAnnounced || !Ledger.announces(words) { summary = words } else {
                hasAnnounced = true
                history.append(.note("You said what you will do, but called no tool, so nothing was done. Do it now. If nothing is left to do, say what came of it."))
                return await stalled() ?? .next
            }
        }
        if summary == nil {
            switch rounds.note(steps) {
            case .fine: break
            case .tell(let what): history.append(.note(what))
            case .stuck(let times): return await relieve(why: Self.stuck) ? .next : .done(.stalled("the same steps \(times) times without an end"))
            }
        }
        if let summary {
            if allVerified, isUnseen {
                history.append(.note("Not finished yet. Your last step hit something you had not named. Its result says what that was and what changed. If that is not what the user wanted, put it right."))
                return .next
            }
            if allVerified {
                if let doubt = ledger.doubt(summary) {
                    failedChecks += 1
                    history.append(.note(doubt))
                    return .next
                }
                // What the model saw in this turn, unless a drag came after it.
                let moves = !hasDragged ? planned.moves : try await work.run { [driver] in try await driver.observePatiently(.elements) }.moves.filter { $0.id > known }
                guard let question = ledger.question(moves) else { return .done(.completed(summary)) }
                history.append(.note(question))
                return .next
            }
            history.append(.note("Not finished: the last action had no confirmed effect. Look again before finishing."))
        } else if !acted, !hasShown { // explaining is what was asked for; `maxRevisits` ends it if it never does
            if let end = await stalled() { return end }
            if !looked { history.append(.note("Continue with an action, or finish.")) }
        }
        return .next
    }

    /// Gives the task to whoever helps out next, if there is anybody left.
    private func relieve(why: String) async -> Bool {
        guard let ask = relief else { return false }
        helpersLeft -= 1
        if helpersLeft <= 0 { relief = nil }
        guard let other = try? await work.run({ await ask() }) else { relief = nil; return false }
        let why = helpersLeft > 0 ? Self.again : why // the first of two is the same model with more time
        model = other
        (fruitless, revisits, seen, failedChecks) = (0, 0, [], 0)
        rounds.startAnew()
        inbox.append(.note(why))
        return true
    }

    /// Counts a step that got nowhere. Looking again counts too, so a model cannot look forever. Whoever helps out is asked before
    /// the task is given up, unless the person, a rule or a restless screen was in the way: a stronger model would meet the same.
    private func stalled(isFault: Bool = true) async -> Turn? {
        fruitless += 1
        if !isFault { hadOtherReasons = true }
        guard fruitless >= limits.maxFruitlessSteps else { return nil }
        let times = fruitless
        if !hadOtherReasons, await relieve(why: Self.stuck) { return .next }
        return .done(.stalled("no progress after \(times) attempts"))
    }
    private static let again = "You are stuck. Do not go on as before. Think it through: what did the user ask for, what does the newest screen show, which of your steps had no effect or the wrong one, and what other way is there? Then act."
    private static let stuck = "You take over from another model that got stuck. Look at what it tried, and find another way."

    // MARK: One action

    private var context: TaskContext {
        TaskContext(userText: history.compactMap { if case .user(let s) = $0 { s } else { nil } }, trust: model.profile.trust)
    }

    private static let lit = "Of your last click nothing was seen but this: the control you hit looks different now. That may be its answer, such as a tool that is chosen or a switch that is on, or only the pointer resting on it. Look at it in the newest screenshot. Do not click it again to be sure: that would do it twice, or take it back. If it looks chosen, or nothing more was to be expected, you are done with it, and say what you saw."

    /// `isFault` when a failure says something about the model, and not about the person, the rules or a restless screen.
    private func step(_ action: Action, warning: String?, plan: inout Plan) async throws -> (StepOutcome, isFault: Bool) {
        // Before everything is checked, not after: a list may sort itself anew while the pointer is on its way.
        let aimed = action.target.flatMap { plan.screen.element(for: $0) }, isScroll = if case .scroll(.element, _, _) = action { true } else { false }
        if let place = aimed.flatMap({ isScroll ? plan.screen.scrollPlace($0) : $0.frame }) ?? action.place {
            emit(.approaching(place))
            try await work.run { [driver] in try await driver.approach(place) }
            try Task.checkCancellation()
        }
        let ready: Gate.Cleared
        switch try await gate.clear(action, warning: warning, plan: plan, for: context) {
        case .stopped(let outcome): if case .refused = outcome { return (outcome, false) } else { return (outcome, true) }
        case .outrun(let why): return (.failed(why), false)
        case .cleared(let cleared): ready = cleared
        }
        plan.pixels = nil
        try Task.checkCancellation()
        emit(.acting(.init(ready.action, label: ready.target?.label, at: ready.target?.frame ?? ready.action.place, app: ready.screen.app, tier: ready.tier)))
        isPosting = true
        do {
            try await work.run { [driver] in try await driver.perform(ready.action, in: ready.screen) }
        } catch let error as DriverError {
            isPosting = false
            switch error {
            case .permissionLost: throw error
            case .partlyDone: return (.interrupted, false)
            case .targetChanged, .staleElement: return (.failed("\(error)"), false)
            default: return (.failed("\(error)"), true)
            }
        }
        let (outcome, after, isLit) = try await witness.confirm(ready)
        isPosting = false
        plan.ownChanges.append((ready.screen, after))
        // "No effect seen" alone makes a model press again, and then an undo is done twice and a switch is off again.
        if isLit, case .click(_, .left, 1, _) = ready.action { inbox.append(.note(Self.lit)) }
        return (outcome, true)
    }
}

extension Action {
    /// A bare coordinate, as an empty rectangle.
    fileprivate var place: Rect<ScreenSpace>? {
        if case .point(let p)? = target { Rect(x: p.x, y: p.y, width: 0, height: 0) } else { nil }
    }
}
