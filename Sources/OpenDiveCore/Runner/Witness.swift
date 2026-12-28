import Foundation
/// The one answer to "did it work?". An action counts as done only when its effect can be seen, in what
/// accessibility says or, where that says nothing, in the pixels.
///
/// It also decides how long to wait, before an answer and before the next look, because the two have to agree.
struct Witness: Sendable {
    let driver: any DesktopDriver
    let work: Work
    let limits: RunLimits

    /// `isLit`: nothing was seen to happen, but the control itself looks different.
    func confirm(_ done: Gate.Cleared) async throws -> (outcome: StepOutcome, after: Snapshot, isLit: Bool) {
        if done.action.isIdle { return (.verified, done.screen, false) } // done once performed; a hover often shows nothing
        let baseline = VisualBaseline(earlier: done.earlier, now: done.latest, target: done.target?.frame)
        let deadline = ContinuousClock.now + limits.settle
        while true {
            let after = try await look()
            if Self.hasEffect(done.action, before: done.screen, after: after) { return (Self.outcome(done, after), after, false) }
            let picture = baseline == nil ? nil : await pixels()
            if let baseline, baseline.shows(changeIn: picture) { return (Self.outcome(done, after), after, false) }
            guard ContinuousClock.now < deadline else { return (.unverified, after, baseline?.showsOnlyTarget(changedIn: picture) ?? false) }
            try await Task.sleep(for: limits.settlePoll)
        }
    }

    /// Lists scroll with momentum and pages slide in. A picture taken halfway shows things where they no longer are.
    func waitUntilStill() async throws {
        let deadline = ContinuousClock.now + limits.rest
        var last = try await look()
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: limits.settlePoll)
            let next = try await look()
            if next.looksSame(as: last) { return }
            last = next
        }
    }

    /// Only ever a hint, so a failed capture must not fail the step.
    func pixels() async -> Fingerprint? {
        (try? await work.run { [driver] in try await driver.fingerprint() }) ?? nil
    }

    private func look() async throws -> Snapshot { try await work.run { [driver] in try await driver.observePatiently(.elements) } }

    /// Text that stands where it was written, an app that is in front and a list that moved are what was wanted. After a click or a
    /// key code only knows that something changed.
    private static func outcome(_ done: Gate.Cleared, _ after: Snapshot) -> StepOutcome {
        func isNamed(_ target: Target) -> Bool { if case .element(let id) = target { done.screen.element(id)?.label.contains { !$0.isWhitespace } ?? false } else { false } }
        let isCertain: Bool
        switch done.action {
        case .click(let target, _, _, _): isCertain = isNamed(target)
        case .drag(let from, let to): isCertain = isNamed(from) && isNamed(to)
        case .key: isCertain = true
        case .hover, .scroll, .type, .setValue, .openApp, .openURL, .wait: return .verified
        }
        return .changed(Effect(hit: done.target.map(Effect.name), changes: Effect.changes(from: done.screen, to: after), isCertain: isCertain))
    }

    private static func hasEffect(_ action: Action, before: Snapshot, after: Snapshot) -> Bool {
        /// By name, or by place: some boxes are named after what they hold, so their name changes with it.
        func isStill(_ field: UIElement, _ e: UIElement) -> Bool { e.role == field.role && (e.label == field.label || field.frame != nil && e.frame == field.frame) }
        switch action {
        case .type(let text, let target):
            guard let field = target.flatMap({ before.element(for: $0) }) ?? before.elements.first(where: \.isFocused) else {
                return !after.looksSame(as: before)
            }
            let old = field.value ?? ""
            return after.elements.contains { isStill(field, $0) && $0.value != old && ($0.value ?? "").contains(text) }
        case .setValue(let id, let text):
            guard let field = before.element(id) else { return false }
            return after.elements.contains { isStill(field, $0) && ($0.value == text || $0.isSameNumber(as: text)) }
        case .openApp(let name):
            // It may have been called "chrome". Whoever finds the app and whoever looks whether it is there go by the same rule.
            return AppCandidate.find(name, in: [AppCandidate(names: [after.app.name], bundleID: after.app.bundleID, url: URL(filePath: "/"))]) != .none
        default:
            return !after.looksSame(as: before)
        }
    }
}

extension Action {
    /// Harmless and always "works", so it proves no progress.
    var isIdle: Bool {
        switch self {
        case .wait, .hover: true
        default: false
        }
    }

    /// Pointer and key actions can change a canvas that accessibility knows nothing about.
    var mayActWithoutTrace: Bool {
        switch self {
        case .click, .drag, .scroll, .key: true
        case .hover, .type, .setValue, .openApp, .openURL, .wait: false
        }
    }
}

extension UIElement {
    /// A month that was given "02" says "2". Only for controls that hold a number: in a text field "02" and "2" are two things.
    fileprivate func isSameNumber(as text: String) -> Bool {
        guard role == "Incrementor" || role == "Slider", let value, let wanted = Double(text) else { return false }
        return Double(value) == wanted
    }
}
