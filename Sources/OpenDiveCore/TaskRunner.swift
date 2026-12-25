import Foundation

public struct RunLimits: Sendable {
    public var maxTurns = 40
    public var maxDuration: Duration = .seconds(600)
    /// How long to wait for an action's effect to show.
    public var settle: Duration = .milliseconds(800)
    public var settlePoll: Duration = .milliseconds(25)
    /// Nil means no cap. A turn whose price is unknown ends a capped task, because the cap cannot be kept.
    public var maxDollars: Double?
    /// Consecutive steps without a visible effect before asking the person for help.
    public var maxFruitlessSteps = 4
    /// Consecutive turns that begin on a screen already seen in this task. Catches going in circles and
    /// waiting forever, where every single step looks fine.
    public var maxRevisits = 6
    /// How long to let a scroll or an animation come to rest before showing the screen to the model.
    public var rest: Duration = .milliseconds(400)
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
    case observing
    case text(String)
    /// The model asked for something impossible. Nothing was done.
    case rejected(String)
    /// `at` is where the target is, when it has a place.
    case acting(Action, label: String?, at: Rect<ScreenSpace>?)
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
    private let model: any ModelClient
    private let policy: any ActionPolicy
    private let approver: any Approver
    private let judge: (any ActionJudge)?
    private let limits: RunLimits
    private let emit: @Sendable (RunnerEvent) -> Void

    private var history: [HistoryItem] = []
    private var turn: Task<Turn, any Error>?
    /// Cancels work in progress. Cancelling only the turn is not enough: for an instant the work exists
    /// and the turn is not yet waiting for it, and an action would slip out after a stop.
    private var inFlight: [Int: @Sendable () -> Void] = [:]
    private var nextWork = 0
    private var isStopped = false
    private var isPaused = false
    private var isRunning = false
    /// What the person said or did since the last turn began. Kept apart so it cannot land in the
    /// middle of a turn that is still winding down.
    private var inbox: [HistoryItem] = []
    private var resumeSignal: CheckedContinuation<Void, Never>?
    private var fruitless = 0
    private var seen: Set<Int> = []
    private var revisits = 0
    private var lastTurnActed = false
    /// The pixels behind the picture the model decided on. Nil once this turn has changed something itself.
    private var plannedPixels: Fingerprint?
    /// The screen just before and just after each of our own actions this turn, to tell our changes from others.
    private var ownChanges: [(before: Snapshot, after: Snapshot)] = []
    /// True from the moment an action may have reached the screen until its outcome is known.
    private var isPosting = false
    private var usage = TokenUsage()

    public init(driver: any DesktopDriver, model: any ModelClient, policy: any ActionPolicy, approver: any Approver,
                judge: (any ActionJudge)? = nil, limits: RunLimits = RunLimits(), onEvent: @escaping @Sendable (RunnerEvent) -> Void = { _ in }) {
        self.driver = driver
        self.model = model
        self.policy = policy
        self.approver = approver
        self.judge = judge
        self.limits = limits
        emit = onEvent
    }

    public var transcript: [HistoryItem] { history }
    public var totalUsage: TokenUsage { usage }

    public func run(_ request: String) async -> TaskResult {
        guard !isRunning else { return .failed("a task is already running") }
        isRunning = true
        history.append(.user(request))
        let result = await loop()
        await driver.releaseAll()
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

    /// The person touched the mouse or keyboard.
    public func pause() async {
        guard isRunning, !isPaused, !isStopped else { return }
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
    public func steer(_ text: String) {
        inbox.append(.user(text))
        fruitless = 0
        revisits = 0
        cancelTurn()
    }

    private func cancelTurn() {
        turn?.cancel()
        for cancel in inFlight.values { cancel() }
    }

    private func wake() {
        resumeSignal?.resume()
        resumeSignal = nil
    }

    // MARK: Loop

    private func loop() async -> TaskResult {
        var deadline = ContinuousClock.now + limits.maxDuration
        for _ in 0..<limits.maxTurns {
            if isStopped { return .stopped }
            if isPaused {
                let start = ContinuousClock.now
                await withCheckedContinuation { resumeSignal = $0 }
                deadline += ContinuousClock.now - start
            }
            if isStopped { return .stopped }
            if ContinuousClock.now > deadline { return .limitReached("time limit") }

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
            case .failure(let error): return .failed("\(error)")
            }
        }
        return .limitReached("step limit")
    }

    private func takeTurn() async throws -> Turn {
        emit(.observing)
        if lastTurnActed { try await waitUntilStill() }
        lastTurnActed = false
        let detail = ObservationDetail.full(model.profile.imageLimits)
        let planned = try await interruptible { [driver] in try await driver.observe(detail) }
        history += inbox
        inbox = []
        history.append(.observation(planned))
        ownChanges = []
        plannedPixels = await fingerprint()
        revisits = seen.insert(planned.looks(with: plannedPixels)).inserted ? 0 : revisits + 1
        if revisits >= limits.maxRevisits { return .done(.stalled("going in circles: the screen has been the same \(revisits) times")) }

        var allVerified = true
        var acted = false
        var looked = false
        var hasShown = false
        var summary: String?
        var record: Int?
        events: for try await event in model.next(history) {
            try Task.checkCancellation()
            switch event {
            case .text(let s):
                history.append(.assistantText(s))
                emit(.text(s))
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
                emit(.show(drawing, on: planned))
            case .rejected(let why):
                acted = true
                allVerified = false
                emit(.rejected(why))
                if let end = stalled() { return end }
                break events
            case .action(let action, let warning):
                acted = true
                lastTurnActed = true
                let outcome: StepOutcome
                do { outcome = try await step(action, warning: warning, planned: planned) } catch {
                    if isPosting { history.append(.result(action, .interrupted)) }
                    isPosting = false
                    throw error
                }
                history.append(.result(action, outcome))
                emit(.outcome(action, outcome))
                if outcome == .verified {
                    if !action.isIdle { fruitless = 0 }
                } else {
                    // The rest of the batch assumed this worked.
                    allVerified = false
                    if let end = stalled() { return end }
                    break events
                }
            case .finished(let s): summary = s
            }
        }
        // A cancelled stream just ends, which must not look like a normal finish.
        try Task.checkCancellation()

        if let summary {
            if allVerified { return .done(.completed(summary)) }
            history.append(.note("Not finished: the last action had no confirmed effect. Look again before finishing."))
        } else if !acted, !hasShown { // explaining is what was asked for; `maxRevisits` ends it if it never does
            if let end = stalled() { return end }
            if !looked { history.append(.note("Continue with an action, or finish.")) }
        }
        return .next
    }

    /// Counts a step that got nowhere. Looking again counts too, so a model cannot look forever.
    private func stalled() -> Turn? {
        fruitless += 1
        return fruitless >= limits.maxFruitlessSteps ? .done(.stalled("no progress after \(fruitless) attempts")) : nil
    }

    // MARK: One action

    private var context: TaskContext {
        TaskContext(userText: history.compactMap { if case .user(let s) = $0 { s } else { nil } }, trust: model.profile.trust)
    }

    private func step(_ action: Action, warning: String?, planned: Snapshot) async throws -> StepOutcome {
        let watchesPixels = action.mayActWithoutTrace
        async let early = watchesPixels ? fingerprint() : nil
        var checked = try await recheck(action, planned: planned)
        let earlier = await early
        guard var (ready, now) = checked else { return .failed("the target changed or disappeared; look again") }
        // Otherwise whatever the app does next on its own would look like the effect of this.
        if ready.needsEnabledTarget, let e = ready.target.flatMap({ now.element(for: $0) }), !e.isEnabled {
            return .failed("that control is disabled")
        }
        let task = context
        // The planned screen can only make it stricter: relabelling a button must not help.
        let live = policy.assess(ready, in: now, for: task), before = policy.assess(action, in: planned, for: task)
        var risk = RiskAssessment.stricter(live, before)
        let flag = warning.map { ScreenText.clean($0, limit: 300) }
        if flag != nil { risk.tier = max(risk.tier, .confirm) }
        if let judge, risk.tier == .runUndoable || risk.tier == .confirm {
            let label = ready.target.flatMap { now.element(for: $0)?.label }
            if let opinion = try await interruptible({ [ready, risk] in await judge.review(ready, targetLabel: label, risk: risk, for: task) }) {
                risk = .stricter(risk, opinion)
            }
        }

        // The person approves what is there now. What the model decided on must be the same thing.
        if risk.tier >= .confirm, risk.tier != .never, someoneElseChanged(action, planned: planned, live: live.details, seen: now.takenAt, for: task) {
            return .failed("the recipient, amount or content changed since you looked; look again")
        }
        risk.details = live.details

        switch risk.tier {
        case .run, .runUndoable: break
        case .never: return .refused(risk.reason)
        case .confirm, .confirmPhysically:
            let request = ApprovalRequest(action: ready, risk: risk, app: now.app, targetLabel: ready.target.flatMap { now.element(for: $0)?.label }, warning: flag)
            guard case .approved(let method, _) = try await interruptible({ [approver] in await approver.approve(request) }) else {
                return .refused("the user did not approve")
            }
            if risk.tier == .confirmPhysically, method != .click, method != .touchID {
                return .refused("this needs a real click or Touch ID from the user")
            }
        }
        if risk.tier >= .confirm || judge != nil {
            // That took time. An approval covers what was shown, not whatever is there now.
            checked = try await recheck(ready, planned: now)
            guard let again = checked else { return .failed("the screen changed while waiting for approval") }
            let fresh = policy.assess(again.0, in: again.1, for: context)
            guard fresh.tier <= risk.tier, Volatile.isSame(live.details, fresh.details, after: again.1.takenAt - now.takenAt) else { return .failed("the screen changed while waiting for approval") }
            (ready, now) = again
        }

        try Task.checkCancellation()
        let target = ready.target.flatMap { now.element(for: $0) }
        let latest = watchesPixels ? await fingerprint() : nil
        // On a canvas there is no element to compare, so the picture at that spot has to do.
        if target == nil, case .point(let p)? = ready.target, let latest, latest.hasNewContent(at: p, since: plannedPixels, restlessSince: earlier) {
            return .failed("the picture changed at that spot; look again")
        }
        plannedPixels = nil
        let baseline = watchesPixels ? VisualBaseline(earlier: earlier, now: latest, target: target?.frame) : nil
        try Task.checkCancellation()
        emit(.acting(ready, label: target?.label, at: target?.frame ?? ready.place))
        isPosting = true
        do {
            try await interruptible { [driver, ready, now] in try await driver.perform(ready, in: now) }
        } catch let error as DriverError {
            isPosting = false
            if case .permissionLost = error { throw error }
            if case .partlyDone = error { return .interrupted }
            return .failed("\(error)")
        }
        let (outcome, after) = try await verify(ready, before: now, baseline: baseline)
        isPosting = false
        ownChanges.append((now, after))
        return outcome
    }

    /// Whether what an approval would cover differs from what the model decided on, apart from what we typed
    /// ourselves since. Compared across every gap between our own actions.
    private func someoneElseChanged(_ action: Action, planned: Snapshot, live: [RiskAssessment.Detail], seen: ContinuousClock.Instant, for task: TaskContext) -> Bool {
        var action = action, screen = planned
        func details() -> [RiskAssessment.Detail] { policy.assess(action, in: screen, for: task).details }
        for (before, after) in ownChanges {
            let expected = details(), then = screen.takenAt
            guard let same = before.rebind(action, from: screen) else { return true }
            (action, screen) = (same, before)
            guard Volatile.isSame(expected, details(), after: before.takenAt - then), let next = after.rebind(action, from: before) else { return true }
            (action, screen) = (next, after)
        }
        return !Volatile.isSame(details(), live, after: seen - screen.takenAt)
    }

    private func recheck(_ action: Action, planned: Snapshot) async throws -> (Action, Snapshot)? {
        let now = try await interruptible { [driver] in try await driver.observe(.elements) }
        return now.rebind(action, from: planned).map { ($0, now) }
    }

    /// Lists scroll with momentum and pages slide in. A picture taken halfway shows things where they no longer are.
    private func waitUntilStill() async throws {
        let deadline = ContinuousClock.now + limits.rest
        var last = try await interruptible { [driver] in try await driver.observe(.elements) }
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: limits.settlePoll)
            let next = try await interruptible { [driver] in try await driver.observe(.elements) }
            if next.looksSame(as: last) { return }
            last = next
        }
    }

    /// Only ever a hint, so a failed capture must not fail the step.
    private func fingerprint() async -> Fingerprint? {
        (try? await interruptible { [driver] in try await driver.fingerprint() }) ?? nil
    }

    private func verify(_ action: Action, before: Snapshot, baseline: VisualBaseline?) async throws -> (StepOutcome, Snapshot) {
        if action.isIdle { return (.verified, before) } // done once performed; a hover often shows nothing
        let deadline = ContinuousClock.now + limits.settle
        while true {
            let after = try await interruptible { [driver] in try await driver.observe(.elements) }
            if Self.hasEffect(action, before: before, after: after) { return (.verified, after) }
            if let baseline, baseline.shows(changeIn: await fingerprint()) { return (.verified, after) }
            guard ContinuousClock.now < deadline else { return (.unverified, after) }
            try await Task.sleep(for: limits.settlePoll)
        }
    }

    static func hasEffect(_ action: Action, before: Snapshot, after: Snapshot) -> Bool {
        switch action {
        case .type(let text, let target):
            guard let field = target.flatMap({ before.element(for: $0) }) ?? before.elements.first(where: \.isFocused) else {
                return !after.looksSame(as: before)
            }
            let old = field.value ?? ""
            return after.elements.contains {
                $0.role == field.role && $0.label == field.label && $0.value != old && ($0.value ?? "").contains(text)
            }
        case .setValue(let id, let text):
            guard let field = before.element(id) else { return false }
            return after.elements.contains { $0.role == field.role && $0.label == field.label && $0.value == text }
        case .openApp(let name):
            return after.app.name.caseInsensitiveCompare(name) == .orderedSame || after.app.bundleID == name
        default:
            return !after.looksSame(as: before)
        }
    }

    /// Returns as soon as the turn is cancelled, even if `work` is stuck inside a hung app.
    private func interruptible<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        try Task.checkCancellation()
        let (stream, out) = AsyncThrowingStream.makeStream(of: T.self)
        let task = Task {
            do { out.yield(try await work()); out.finish() } catch { out.finish(throwing: error) }
        }
        // No suspension since the check above, so a stop sees either no work or all of it.
        let id = nextWork
        nextWork += 1
        inFlight[id] = { task.cancel() }
        defer { inFlight[id] = nil }
        out.onTermination = { if case .cancelled = $0 { task.cancel() } }
        for try await value in stream {
            try Task.checkCancellation()
            return value
        }
        throw CancellationError()
    }
}

extension Action {
    /// Harmless and always "works", so it proves no progress.
    fileprivate var isIdle: Bool {
        switch self {
        case .wait, .hover: true
        default: false
        }
    }

    /// A bare coordinate, as an empty rectangle.
    fileprivate var place: Rect<ScreenSpace>? {
        if case .point(let p)? = target { Rect(x: p.x, y: p.y, width: 0, height: 0) } else { nil }
    }

    fileprivate var needsEnabledTarget: Bool {
        switch self {
        case .click, .type, .setValue: true
        default: false
        }
    }

    /// Pointer and key actions can change a canvas that accessibility knows nothing about.
    fileprivate var mayActWithoutTrace: Bool {
        switch self {
        case .click, .drag, .scroll, .key: true
        case .hover, .type, .setValue, .openApp, .openURL, .wait: false
        }
    }
}
