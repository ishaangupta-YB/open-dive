/// What the model decided on, and what we have changed ourselves since.
struct Plan: Sendable {
    let screen: Snapshot
    /// The pixels behind the picture it saw. Nil once this turn has changed something itself.
    var pixels: Fingerprint?
    /// The screen just before and just after each of our own actions this turn, to tell our changes from others.
    var ownChanges: [(before: Snapshot, after: Snapshot)] = []
}

/// The one way to an effect. Takes an action and the screen it was decided on, and gives back the same action for the
/// screen of this moment, or the reason why it may not happen.
///
/// Everything is here: the target is looked for again, the policy judges both screens, the provider's own flag and a
/// second opinion can only make it stricter, the person approves what is there now, and after that it is all checked once more.
struct Gate: Sendable {
    let driver: any DesktopDriver
    let policy: any ActionPolicy
    let approver: any Approver
    let judge: (any ActionJudge)?
    let work: Work
    let witness: Witness
    let deadline: Deadline
    let patience: Duration

    /// An action that may be performed on `screen`, now.
    struct Cleared: Sendable {
        var action: Action
        var screen: Snapshot
        var target: UIElement?
        var tier: RiskTier
        /// Pixels from when the check began and from just now, for actions that may leave no other trace.
        var earlier: Fingerprint?, latest: Fingerprint?
    }

    enum Ruling: Sendable {
        case cleared(Cleared), stopped(StepOutcome)
        /// Nothing was done because the screen went on without us. No fault of whoever decided.
        case outrun(String)
    }

    func clear(_ action: Action, warning: String?, plan: Plan, for task: TaskContext) async throws -> Ruling {
        let planned = plan.screen, watchesPixels = action.mayActWithoutTrace
        async let early = watchesPixels ? witness.pixels() : nil
        var checked = try await recheck(action, plan)
        let earlier = await early
        guard var (ready, now) = checked else { return .outrun("the target changed or disappeared; look again") }
        // Otherwise whatever the app does next on its own would look like the effect of this.
        if ready.needsEnabledTarget, let e = ready.target.flatMap({ now.element(for: $0) }), !e.isEnabled {
            return .stopped(.failed("that control is disabled"))
        }
        if case .click(.element(let id), _, _, _) = ready, let e = now.element(id), let inside = now.other(inTheMiddleOf: e) {
            return .stopped(.failed("a click there would hit the \(inside.role) \"\(ScreenText.clean(inside.label, limit: 60))\" inside it; choose exactly what you mean"))
        }
        // The planned screen can only make it stricter: relabelling a button must not help.
        let live = policy.assess(ready, in: now, for: task), before = policy.assess(action, in: planned, for: task)
        var risk = RiskAssessment.stricter(live, before)
        let flag = warning.map { ScreenText.clean($0, limit: 300) }
        if flag != nil { risk.tier = max(risk.tier, .confirm) }
        if let judge, risk.tier == .runUndoable || risk.tier == .confirm {
            let label = ready.target.flatMap { now.element(for: $0)?.label }
            if let opinion = try await work.run({ [ready, risk] in await judge.review(ready, targetLabel: label, risk: risk, for: task) }) {
                risk = .stricter(risk, opinion)
            }
        }

        // The person approves what is there now. What the model decided on must be the same thing.
        if risk.tier >= .confirm, risk.tier != .never, someoneElseChanged(action, plan: plan, live: live.details, seen: now.takenAt, for: task) {
            return .outrun("the recipient, amount or content changed since you looked; look again")
        }
        risk.details = live.details

        switch risk.tier {
        case .run, .runUndoable: break
        case .never: return .stopped(.refused(risk.reason))
        case .confirm, .confirmPhysically:
            let request = ApprovalRequest(action: ready, risk: risk, app: now.app, targetLabel: ready.target.flatMap { now.element(for: $0)?.label }, warning: flag)
            deadline.hold()
            defer { deadline.goOn() }
            guard case .approved(let method, _) = try await work.run({ [approver] in await approver.approve(request) }) else {
                return .stopped(.refused("the user did not approve"))
            }
            if risk.tier == .confirmPhysically, method != .click, method != .touchID, method != .standing {
                return .stopped(.refused("this needs a real click or Touch ID from the user"))
            }
        }
        if risk.tier >= .confirm || judge != nil {
            // That took time. An approval covers what was shown, not whatever is there now.
            checked = try await recheck(ready, Plan(screen: now))
            guard let again = checked else { return .outrun("the screen changed while waiting for approval") }
            let fresh = policy.assess(again.0, in: again.1, for: task)
            guard fresh.tier <= risk.tier, Volatile.isSame(live.details, fresh.details, after: again.1.takenAt - now.takenAt) else {
                return .outrun("the screen changed while waiting for approval")
            }
            (ready, now) = again
        }

        try Task.checkCancellation()
        let target = ready.target.flatMap { now.element(for: $0) }
        let latest = watchesPixels ? await witness.pixels() : nil
        // On a canvas there is no element to compare, so the picture at that spot has to do.
        if target == nil, case .point(let p)? = ready.target, let latest, latest.hasNewContent(at: p, since: plan.pixels, restlessSince: earlier) {
            return .outrun("the picture changed at that spot; look again")
        }
        return .cleared(Cleared(action: ready, screen: now, target: target, tier: risk.tier, earlier: earlier, latest: latest))
    }

    /// Whether what an approval would cover differs from what the model decided on, apart from what we typed
    /// ourselves since. Compared across every gap between our own actions.
    private func someoneElseChanged(_ action: Action, plan: Plan, live: [RiskAssessment.Detail], seen: ContinuousClock.Instant, for task: TaskContext) -> Bool {
        var action = action, screen = plan.screen
        func details() -> [RiskAssessment.Detail] { policy.assess(action, in: screen, for: task).details }
        for (before, after) in plan.ownChanges {
            let expected = details(), then = screen.takenAt
            guard let same = before.rebind(action, from: screen) else { return true }
            (action, screen) = (same, before)
            guard Volatile.isSame(expected, details(), after: before.takenAt - then), let next = after.rebind(action, acrossOwnStepFrom: before) else { return true }
            (action, screen) = (next, after)
        }
        return !Volatile.isSame(details(), live, after: seen - screen.takenAt)
    }

    /// Lists settle a moment after something was dropped, and a control can be missing from one reading. So a look that does
    /// not find the target is followed by a few more before anybody is told that it is gone. Each asks everything anew.
    private func recheck(_ action: Action, _ plan: Plan) async throws -> (Action, Snapshot)? {
        let end = ContinuousClock.now + patience
        while true {
            if let found = try await look(for: action, plan) { return found }
            guard ContinuousClock.now < end else { return nil }
            try await Task.sleep(for: .milliseconds(40))
        }
    }

    private func look(for action: Action, _ plan: Plan) async throws -> (Action, Snapshot)? {
        let now = try await work.run { [driver] in try await driver.observePatiently(.elements) }
        var last = plan.screen
        // Keys go to the focus. Our own steps may have moved it, and nobody else may, in any gap between them.
        if action.goesToFocus {
            for (before, after) in plan.ownChanges {
                guard before.rebind(action, from: last) != nil, after.rebind(action, acrossOwnStepFrom: before) != nil else { return nil }
                last = after
            }
        }
        return now.rebind(action, from: last).map { ($0, now) }
    }
}

extension Snapshot {
    /// A group is clicked in its middle, and what lies there gets the click: "Main" was judged, and "Shop" was opened.
    /// Fine when the group is only a frame around that one thing and says so in its name.
    fileprivate func other(inTheMiddleOf e: UIElement) -> UIElement? {
        guard !Scene.isControl(e), !Scene.isInput(e), let middle = e.frame?.center, let hit = element(at: middle), hit.id != e.id,
              Scene.isControl(hit) || Scene.isInput(hit), hit.label.isEmpty || !e.label.localizedCaseInsensitiveContains(hit.label) else { return nil }
        return hit
    }
}

extension Action {
    fileprivate var needsEnabledTarget: Bool {
        switch self {
        case .click, .type, .setValue: true
        default: false
        }
    }
}
