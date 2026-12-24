import Foundation
import OpenDiveTestKit
@testable import OpenDiveCore

/// Short ways to put something on a screen and ask the policy about it.
enum Policy {
    static let standard = StandardPolicy(ownBundleID: "dev.own")
    static let trusted = TaskContext(trust: .standard)

    static func assess(_ action: (Snapshot) -> Action, _ snapshot: Snapshot, said: String..., trust: ModelProfile.Trust = .standard) -> RiskAssessment {
        standard.assess(action(snapshot), in: snapshot, for: TaskContext(userText: said, trust: trust))
    }
    static func click(_ label: String, role: String = "Button", app: String = "com.example.app", url: String? = nil, trust: ModelProfile.Trust = .standard) -> RiskAssessment {
        assess({ $0.click(0) }, .init(app: app, url: url, [.init(role, label)]), trust: trust)
    }
}

/// One thing on a test screen.
struct Thing {
    var role: String, label: String, value: String?, subrole = "", hints: [String] = [], parent: Int?, frame: Rect<ScreenSpace>?
    var isFocused = false, isSecure = false, isDefault = false, isSelected = false
    init(_ role: String, _ label: String = "", value: String? = nil, subrole: String = "", hints: [String] = [], in parent: Int? = nil,
         frame: Rect<ScreenSpace>? = nil, focused: Bool = false, secure: Bool = false, isDefault: Bool = false, selected: Bool = false) {
        self.role = role; self.label = label; self.value = value; self.subrole = subrole; self.hints = hints
        self.parent = parent; self.frame = frame; isFocused = focused; isSecure = secure; self.isDefault = isDefault; isSelected = selected
    }
}

extension Snapshot {
    init(app: String = "com.example.app", title: String = "", url: String? = nil, _ things: [Thing]) {
        self.init(generation: 1, app: AppInfo(bundleID: app, name: app, windowTitle: title, url: url), elements: things.enumerated().map { i, t in
            UIElement(id: ElementID(generation: 1, index: i), parent: t.parent, role: t.role, subrole: t.subrole, label: t.label, hints: t.hints, value: t.value,
                      frame: t.frame, isFocused: t.isFocused, isSecure: t.isSecure, isDefault: t.isDefault, isSelected: t.isSelected)
        })
    }
    func click(_ i: Int) -> Action { .click(.element(elements[i].id)) }
    func target(_ i: Int) -> Target { .element(elements[i].id) }
}

/// Shows exactly the screens it is given, one per look (1-based), and records what is done to them.
struct SlideShow: DesktopDriver {
    actor Record {
        var looks = 0, performed: [Action] = []
        func look() -> Int { looks += 1; return looks }
        func add(_ a: Action) { performed.append(a) }
    }
    let record = Record()
    let screen: @Sendable (Int) async -> Snapshot

    func observe(_ detail: ObservationDetail) async throws -> Snapshot {
        let n = await record.look()
        var s = await screen(n)
        s.generation = n
        s.takenAt = .now
        for i in s.elements.indices { s.elements[i].id = ElementID(generation: n, index: i) }
        return s
    }
    func perform(_ action: Action, in snapshot: Snapshot) async throws { await record.add(action) }
    func releaseAll() async {}
}

extension Policy {
    /// One action through the real runner. `after` replaces the screen once the person has been asked.
    static func run(_ screen: Snapshot, live: Snapshot? = nil, after: Snapshot? = nil, said: String = "carry on", trust: ModelProfile.Trust = .standard, warning: String? = nil,
                    judge: (any ActionJudge)? = nil, answer: ApprovalAnswer = .denied, _ act: @escaping @Sendable (Snapshot) -> Action) async -> (done: Int, asked: [ApprovalRequest]) {
        let person = FakeApprover { _ in answer }
        let desk = SlideShow { n in await person.requests.isEmpty ? (n == 1 ? screen : live ?? screen) : after ?? live ?? screen }
        let model = ScriptedModel([{ @Sendable h in [.action(act(h.lastSnapshot), warning: warning)] }], profile: ModelProfile(id: "x", trust: trust))
        var limits = RunLimits()
        limits.settle = .zero
        limits.rest = .zero
        limits.maxTurns = 1
        _ = await TaskRunner(driver: desk, model: model, policy: standard, approver: person, judge: judge, limits: limits).run(said)
        return await (desk.record.performed.count, person.requests)
    }
}
