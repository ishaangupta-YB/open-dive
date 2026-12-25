import OpenDiveCore
import OpenDiveTestKit
import Testing

/// Keys and typing without a target go to the focus. Our own steps may move it, nobody else may.
@Suite(.timeLimit(.minutes(1))) struct FocusTests {
    /// Fields that Tab goes through, and Return leaves. `typed` is what reached which field.
    actor Form: DesktopDriver {
        var fields = ["First", "Last", "City"], values = ["", "", ""], focus: Int? = 0
        var app = AppInfo(bundleID: "a", name: "A", windowTitle: "Form", windowID: 7), extra: [UIElement] = [], secure: Int?
        var performed: [Action] = [], generation = 0, looks = 0
        var onReturn: @Sendable (isolated Form) -> Void = { $0.focus = nil }
        /// Runs before the look that follows the n-th action, after its effect was seen.
        var afterStep: [Int: @Sendable (isolated Form) -> Void] = [:]

        func set(_ change: @Sendable (isolated Form) -> Void) { change(self) }
        func observe(_ detail: ObservationDetail) -> Snapshot {
            // The first look after a step belongs to the check whether it worked, the second to the next step.
            looks += 1
            if looks == 2 { afterStep[performed.count]?(self) }
            generation += 1
            var all = fields.indices.map { UIElement(id: .init(generation: generation, index: $0), role: "TextField", label: fields[$0], value: values[$0], frame: Rect(x: 0, y: Double($0) * 30, width: 200, height: 20), isFocused: focus == $0, isSecure: secure == $0) }
            for e in extra { all.append(UIElement(id: .init(generation: generation, index: all.count), role: e.role, label: e.label, isFocused: e.isFocused)) }
            return Snapshot(generation: generation, app: app, elements: all)
        }
        func perform(_ action: Action, in snapshot: Snapshot) throws {
            performed.append(action)
            looks = 0
            switch action {
            case .type(let text, nil): if let focus { values[focus] += text }
            case .key(.tab, _): focus = focus.map { ($0 + 1) % fields.count } ?? 0
            case .key(.enter, _): onReturn(self)
            default: values[1] += "." // some effect that leaves the focus alone
            }
        }
        func releaseAll() {}
    }

    static func run(_ form: Form, _ steps: [Action]) async -> [HistoryItem] {
        let model = ScriptedModel([{ _ in steps.map { .action($0) } + [.finished(summary: "ok")] }, { _ in [.finished(summary: "It was not done.")] }])
        var limits = RunLimits()
        (limits.settle, limits.settlePoll, limits.rest) = (.milliseconds(10), .milliseconds(1), .zero)
        let runner = TaskRunner(driver: form, model: model, policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in true }, limits: limits)
        _ = await runner.run("fill in the form")
        return await runner.transcript
    }

    @Test func aFormIsFilledInOneBatch() async {
        let form = Form()
        _ = await Self.run(form, [.type("Ann"), .key(.tab), .type("Lee"), .key(.tab), .type("Rome")])
        #expect(await form.values == ["Ann", "Lee", "Rome"])
    }

    /// The case from Finder: a name, Return, and the shortcut for the next folder.
    @Test func ourOwnReturnMayMoveTheFocus() async {
        let form = Form()
        _ = await Self.run(form, [.type("Images"), .key(.enter), .key(.character("n"), modifiers: [.command, .shift])])
        #expect(await form.performed.count == 3)
    }

    @Test func aForeignMoveBetweenOurStepsIsRefused() async {
        for step in 1...3 {
            let form = Form()
            await form.set { $0.afterStep = [step: { $0.focus = 2 }] }
            _ = await Self.run(form, [.type("Ann"), .key(.tab), .type("Lee"), .type("!")])
            #expect(await form.performed.count == step, "\(step)")
            #expect(await form.values[2].isEmpty)
        }
    }

    /// The gap before a step that needs no focus counts as well: what is typed after it still belongs to the plan.
    @Test func aForeignMoveIsNotForgottenOverAClick() async {
        let form = Form()
        await form.set { $0.afterStep = [1: { $0.focus = 2 }] }
        let model = ScriptedModel([{ h in [.action(.type("Ann")), .action(.scroll(h.find("Last"), dx: 0, dy: 10)), .action(.type("Lee"))] }, { _ in [.finished(summary: "It was not done.")] }])
        _ = await TaskRunner(driver: form, model: model, policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in true }, limits: LimitTests.fast { _ in }).run("x")
        #expect(await form.performed.count == 2)
        #expect(await form.values[2].isEmpty)
    }

    @Test func whatReturnOpenedIsLookedAtFirst() async {
        let openings: [@Sendable (isolated Form) -> Void] = [
            { $0.extra = [UIElement(id: .init(generation: 0, index: 0), role: "Sheet", label: "Replace the file?")] },
            { $0.extra = [UIElement(id: .init(generation: 0, index: 0), role: "Sheet", label: "Rename"), UIElement(id: .init(generation: 0, index: 1), role: "TextField", label: "Name", isFocused: true)]; $0.focus = nil },
            { $0.app.windowID = 8 }, { $0.app.windowTitle = "Next page" }, { $0.app.url = "https://example.com/next"; $0.focus = 1 },
        ]
        for (i, opening) in openings.enumerated() {
            let form = Form()
            await form.set { $0.onReturn = opening }
            _ = await Self.run(form, [.type("Ann"), .key(.enter), .type("Lee")])
            #expect(await form.performed == [.type("Ann"), .key(.enter)], "\(i)")
        }
    }

    /// The dialog that comes a moment later, without taking the focus in a way anybody can see.
    @Test func aLateDialogIsNoticedToo() async {
        let form = Form()
        await form.set { $0.afterStep = [2: { $0.extra = [UIElement(id: .init(generation: 0, index: 0), role: "Sheet", label: "Replace the file?")] }] }
        _ = await Self.run(form, [.type("Ann"), .key(.enter), .type("Lee")])
        #expect(await form.performed.count == 2)
    }

    @Test func tabIntoAPasswordFieldTypesNothing() async {
        let form = Form()
        await form.set { $0.secure = 1 }
        let history = await Self.run(form, [.type("Ann"), .key(.tab), .type("hunter2")])
        #expect(await form.performed.count == 2)
        #expect(history.contains { if case .result(.type("hunter2", _), .refused) = $0 { true } else { false } })
    }
}
