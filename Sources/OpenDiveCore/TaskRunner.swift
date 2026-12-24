import Foundation

public struct RunLimits: Sendable {
    public var maxTurns = 40
    public var maxDuration: Duration = .seconds(600)
    /// How long to wait for an action's effect to show.
    public var settle: Duration = .milliseconds(800)
    public var settlePoll: Duration = .milliseconds(25)
    /// Consecutive steps without a visible effect before asking the person for help.
    public var maxFruitlessSteps = 4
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
    case acting(Action, label: String?)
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
    private let limits: RunLimits
    private let emit: @Sendable (RunnerEvent) -> Void

    private var history: [HistoryItem] = []
    private var turn: Task<Turn, any Error>?
    private var isStopped = false
    private var isPaused = false
    private var isRunning = false
    private var hasUnreadSteer = false
    private var resumeSignal: CheckedContinuation<Void, Never>?
    private var fruitless = 0
    private var usage = TokenUsage()

    public init(driver: any DesktopDriver, model: any ModelClient, policy: any ActionPolicy, approver: any Approver,
                limits: RunLimits = RunLimits(), onEvent: @escaping @Sendable (RunnerEvent) -> Void = { _ in }) {
        self.driver = driver
        self.model = model
        self.policy = policy
        self.approver = approver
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
        turn?.cancel()
        wake()
        await driver.releaseAll()
    }

    /// The person touched the mouse or keyboard.
    public func pause() async {
        guard isRunning, !isPaused, !isStopped else { return }
        isPaused = true
        turn?.cancel()
        emit(.paused)
        await driver.releaseAll()
    }

    public func resume() {
        guard isPaused else { return }
        isPaused = false
        history.append(.note("The user took control for a while. The screen may have changed; look again."))
        emit(.resumed)
        wake()
    }

    /// A correction while working. Replaces the current plan and keeps everything learned so far.
    public func steer(_ text: String) {
        history.append(.user(text))
        fruitless = 0
        hasUnreadSteer = true
        turn?.cancel()
    }

    private func wake() {
        resumeSignal?.resume()
        resumeSignal = nil
    }

    // MARK: Loop

    private func loop() async -> TaskResult {
        let deadline = ContinuousClock.now + limits.maxDuration
        for _ in 0..<limits.maxTurns {
            if isStopped { return .stopped }
            if isPaused { await withCheckedContinuation { resumeSignal = $0 } }
            if isStopped { return .stopped }
            if ContinuousClock.now > deadline { return .limitReached("time limit") }

            let task = Task { try await self.takeTurn() }
            turn = task
            let outcome = await task.result
            turn = nil
            if isStopped { return .stopped }
            switch outcome {
            case .success(.done) where hasUnreadSteer: continue // the correction arrived just as it finished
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
        let planned = try await interruptible { [driver] in try await driver.observe(.full) }
        history.append(.observation(planned))
        hasUnreadSteer = false

        var allVerified = true
        var acted = false
        var summary: String?
        events: for try await event in model.next(history) {
            try Task.checkCancellation()
            switch event {
            case .text(let s):
                history.append(.assistantText(s))
                emit(.text(s))
            case .usage(let u):
                usage = usage + u
                emit(.usage(usage))
            case .action(let action):
                acted = true
                let outcome = try await step(action, planned: planned)
                history.append(.result(action, outcome))
                emit(.outcome(action, outcome))
                if outcome == .verified {
                    fruitless = 0
                } else {
                    // The rest of the batch assumed this worked.
                    allVerified = false
                    fruitless += 1
                    if fruitless >= limits.maxFruitlessSteps { return .done(.stalled("no progress after \(fruitless) attempts")) }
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
        } else if !acted {
            fruitless += 1
            if fruitless >= limits.maxFruitlessSteps { return .done(.stalled("the model stopped acting")) }
            history.append(.note("Continue with an action, or finish."))
        }
        return .next
    }

    // MARK: One action

    private func step(_ action: Action, planned: Snapshot) async throws -> StepOutcome {
        var checked = try await recheck(action, planned: planned)
        guard var (ready, now) = checked else { return .failed("the target changed or disappeared; look again") }
        // The planned screen can only make it stricter: relabelling a button must not help.
        let before = policy.assess(action, in: planned), after = policy.assess(ready, in: now)
        let risk = before.tier > after.tier ? before : after

        switch risk.tier {
        case .run, .runUndoable: break
        case .never: return .refused(risk.reason)
        case .confirm, .confirmPhysically:
            let request = ApprovalRequest(action: ready, tier: risk.tier, reason: risk.reason, app: now.app,
                                          targetLabel: ready.target.flatMap { now.element(for: $0)?.label })
            guard try await interruptible({ [approver] in await approver.approve(request) }) else {
                return .refused("the user did not approve")
            }
            // Approval took time. It covers what was shown, not whatever is there now.
            checked = try await recheck(ready, planned: now)
            guard let again = checked, policy.assess(again.0, in: again.1).tier <= risk.tier else {
                return .failed("the screen changed while waiting for approval")
            }
            (ready, now) = again
        }

        try Task.checkCancellation()
        emit(.acting(ready, label: ready.target.flatMap { now.element(for: $0)?.label }))
        do {
            try await interruptible { [driver, ready, now] in try await driver.perform(ready, in: now) }
        } catch let error as DriverError {
            return .failed("\(error)")
        }
        return try await verify(ready, before: now)
    }

    private func recheck(_ action: Action, planned: Snapshot) async throws -> (Action, Snapshot)? {
        let now = try await interruptible { [driver] in try await driver.observe(.elements) }
        return now.rebind(action, from: planned).map { ($0, now) }
    }

    private func verify(_ action: Action, before: Snapshot) async throws -> StepOutcome {
        if case .wait = action { return .verified }
        let deadline = ContinuousClock.now + limits.settle
        while true {
            let after = try await interruptible { [driver] in try await driver.observe(.elements) }
            if Self.hasEffect(action, before: before, after: after) { return .verified }
            guard ContinuousClock.now < deadline else { return .unverified }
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
        out.onTermination = { if case .cancelled = $0 { task.cancel() } }
        for try await value in stream {
            try Task.checkCancellation()
            return value
        }
        throw CancellationError()
    }
}
