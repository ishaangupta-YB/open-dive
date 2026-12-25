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
    private let gate: Gate
    private let work = Work()
    private let limits: RunLimits
    private let emit: @Sendable (RunnerEvent) -> Void

    private var history: [HistoryItem] = []
    private var turn: Task<Turn, any Error>?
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
    /// True from the moment an action may have reached the screen until its outcome is known.
    private var isPosting = false
    private var usage = TokenUsage()

    public init(driver: any DesktopDriver, model: any ModelClient, policy: any ActionPolicy, approver: any Approver,
                judge: (any ActionJudge)? = nil, limits: RunLimits = RunLimits(), onEvent: @escaping @Sendable (RunnerEvent) -> Void = { _ in }) {
        self.driver = driver
        self.model = model
        gate = Gate(driver: driver, policy: policy, approver: approver, judge: judge, work: work)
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
        work.cancelAll()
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
        let planned = try await work.run { [driver] in try await driver.observe(detail) }
        history += inbox
        inbox = []
        history.append(.observation(planned))
        var plan = Plan(screen: planned, pixels: await fingerprint())
        revisits = seen.insert(planned.looks(with: plan.pixels)).inserted ? 0 : revisits + 1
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
                do { outcome = try await step(action, warning: warning, plan: &plan) } catch {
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

    private func step(_ action: Action, warning: String?, plan: inout Plan) async throws -> StepOutcome {
        let ready: Gate.Cleared
        switch try await gate.clear(action, warning: warning, plan: plan, for: context) {
        case .stopped(let outcome): return outcome
        case .cleared(let cleared): ready = cleared
        }
        plan.pixels = nil
        try Task.checkCancellation()
        emit(.acting(ready.action, label: ready.target?.label, at: ready.target?.frame ?? ready.action.place))
        isPosting = true
        do {
            try await work.run { [driver] in try await driver.perform(ready.action, in: ready.screen) }
        } catch let error as DriverError {
            isPosting = false
            if case .permissionLost = error { throw error }
            if case .partlyDone = error { return .interrupted }
            return .failed("\(error)")
        }
        let baseline = VisualBaseline(earlier: ready.earlier, now: ready.latest, target: ready.target?.frame)
        let (outcome, after) = try await verify(ready.action, before: ready.screen, baseline: baseline)
        isPosting = false
        plan.ownChanges.append((ready.screen, after))
        return outcome
    }

    /// Lists scroll with momentum and pages slide in. A picture taken halfway shows things where they no longer are.
    private func waitUntilStill() async throws {
        let deadline = ContinuousClock.now + limits.rest
        var last = try await work.run { [driver] in try await driver.observe(.elements) }
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: limits.settlePoll)
            let next = try await work.run { [driver] in try await driver.observe(.elements) }
            if next.looksSame(as: last) { return }
            last = next
        }
    }

    /// Only ever a hint, so a failed capture must not fail the step.
    private func fingerprint() async -> Fingerprint? {
        (try? await work.run { [driver] in try await driver.fingerprint() }) ?? nil
    }

    private func verify(_ action: Action, before: Snapshot, baseline: VisualBaseline?) async throws -> (StepOutcome, Snapshot) {
        if action.isIdle { return (.verified, before) } // done once performed; a hover often shows nothing
        let deadline = ContinuousClock.now + limits.settle
        while true {
            let after = try await work.run { [driver] in try await driver.observe(.elements) }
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
}
