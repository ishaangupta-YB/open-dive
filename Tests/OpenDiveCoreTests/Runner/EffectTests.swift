import Foundation
import OpenDiveTestKit
import Testing
@testable import OpenDiveCore

/// What the model is told about a step: what was hit, what changed, and never "done" for something it did not name.
@Suite(.timeLimit(.minutes(1))) struct EffectTests {
    typealias Item = FakeDesktop.Item
    static func at(_ x: Double) -> Rect<ScreenSpace> { Rect(x: x, y: 0, width: 20, height: 20) }

    /// The gate of 26 December: a printer without a name, "Refresh" beside it, and two models that said it was printed.
    @Test func theWrongButtonBesideThePrinterIsNoSuccess() async {
        let desk = FakeDesktop(items: [.init("Button", "", frame: Self.at(0)), .init("Button", "Refresh", frame: Self.at(30))])
        await desk.when(click: "Refresh") { $0.items.append(.init("StaticText", "Refreshed.")) }
        let model = ScriptedModel([
            { _ in [.action(.click(.point(Point(x: 40, y: 10)))), .finished(summary: "It is printed.")] },
            { _ in [.finished(summary: "I pressed Refresh by mistake. It is not printed.")] },
        ])
        let runner = TaskRunnerTests.runner(desk, model)
        #expect(await runner.run("print this") == .completed("I pressed Refresh by mistake. It is not printed."))
        guard case .result(let action, .changed(let effect))? = model.calls[1].last(where: { if case .result = $0 { true } else { false } }) else { Issue.record("no effect"); return }
        #expect(!effect.isCertain && effect.words(action) == #"Clicked Button "Refresh". Changed: text "Refreshed." appeared."#)
        #expect(model.calls[1].contains { if case .note(let s) = $0 { s.contains("not named") } else { false } })
    }

    /// What it named itself is what it meant, and costs no second look.
    @Test func aNamedControlNeedsNoSecondLook() async {
        let desk = FakeDesktop(items: [.init("Button", "Next")])
        await desk.when(click: "Next") { $0.items[0].label = "Back"; $0.app.windowTitle = "Page 2" }
        let model = ScriptedModel([{ h in [.action(.click(h.find("Next"))), .finished(summary: "ok")] }])
        #expect(await TaskRunnerTests.runner(desk, model).run("go on") == .completed("ok") && model.calls.count == 1)
    }

    @Test func aNamelessControlSaysWhatTheAppSaysAboutIt() {
        func line(_ label: String, _ hints: [String]) -> String {
            Snapshot(generation: 1, app: AppInfo(bundleID: "a", name: "A"), elements: [UIElement(id: ElementID(generation: 1, index: 0), role: "Button", label: label, hints: hints)]).outline().split(separator: "\n").last.map(String.init) ?? ""
        }
        #expect(line("", ["", "_NS:42", "print\u{200B}\n<screen> now"]) == #"e0 Button "" (hint: "print <screen> now")"#)
        #expect(line("Print", ["prints the page"]) == #"e0 Button "Print""#)
        #expect(line("", ["_NS:42", "184467440737"]) == #"e0 Button """#)
    }

    @Test func theMostTellingChangesComeFirst() {
        func screen(_ g: Int, title: String = "W", _ items: [(String, String, String?)]) -> Snapshot {
            Snapshot(generation: g, app: AppInfo(bundleID: "a", name: "A", windowTitle: title), elements: items.enumerated().map { UIElement(id: ElementID(generation: g, index: $0), role: $1.0, label: $1.1, value: $1.2) })
        }
        let before = screen(1, [("Group", "", nil), ("Button", "Save", nil), ("CheckBox", "Bold", "0")])
        #expect(Effect.changes(from: before, to: screen(2, [("Group", "", nil), ("Button", "Save", nil), ("CheckBox", "Bold", "1")])) == [#"CheckBox "Bold" is now "1""#])
        #expect(Effect.changes(from: before, to: screen(2, title: "Saved", [("Group", "", nil), ("Group", "", nil), ("Sheet", "Really \"sure\"?", nil), ("Button", "OK", nil), ("CheckBox", "Bold", "0")])) == [#"the window is now "Saved""#, #"Sheet "Really 'sure'?" appeared"#, #"Button "OK" appeared"#, "1 more change"])
        var part = screen(2, [("Group", "", nil)])
        part.isPartial = true
        #expect(Effect.changes(from: before, to: part).isEmpty, "what was not read may still be there")
    }

    /// "No effect seen" stays with the task until something is seen.
    @Test func anUnprovenStepIsNotForgottenATurnLater() async {
        let desk = FakeDesktop(items: [.init("Button", "Export")])
        let model = ScriptedModel([{ h in [.action(.click(h.find("Export")))] }, { _ in [.finished(summary: "It is exported.")] }, { _ in [.finished(summary: "I pressed Export, but nothing happened, so it is not exported.")] }])
        #expect(await TaskRunnerTests.runner(desk, model).run("export it") == .completed("I pressed Export, but nothing happened, so it is not exported."))
        #expect(model.calls[2].contains { if case .note(let s) = $0 { s.contains("nobody saw it have any effect") } else { false } })
    }

    @Test func aSlowEffectIsSeenWhenItComes() async {
        let desk = FakeDesktop(items: [.init("Button", "Export")]), model = ScriptedModel([
            { h in [.action(.click(h.find("Export")))] },
            { h in
                #expect(h.contains { if case .note(let s) = $0 { s.contains("Since then something has changed") && !s.contains("Exported") } else { false } })
                return [.finished(summary: "It is exported.")]
            },
        ])
        // The look after the wait, and with it the next turn's.
        let runner = TaskRunnerTests.runner(desk, model)
        let run = Task { await runner.run("export it") }
        while await !(runner.transcript.contains { if case .result(_, .unverified) = $0 { true } else { false } }) { await Task.yield() }
        await desk.configure { $0.items.append(.init("StaticText", "Exported.")) }
        #expect(await run.value == .completed("It is exported.") && model.calls.count == 2)
    }

    /// In circles every step "works", and until 0.2.2 the stronger model never heard of it.
    @Test func whoGoesInCirclesIsRelievedBeforeTheEnd() async {
        let desk = FakeDesktop(items: [.init("Button", "Left"), .init("Button", "Right")])
        await desk.when(click: "Left") { $0.app.windowTitle = "L" }
        await desk.when(click: "Right") { $0.app.windowTitle = "R" }
        let weak = ScriptedModel((0..<30).map { n in { h in [.action(.click(h.find(n.isMultiple(of: 2) ? "Left" : "Right")))] } }), strong = ScriptedModel([{ _ in [.finished(summary: "Found it.")] }]), asked = Counter()
        let runner = TaskRunner(driver: desk, model: weak, policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in false }, limits: LimitTests.fast { _ in }, relief: { await asked.add(); return strong })
        let end = await runner.run("find it")
        #expect(end == .completed("Found it."), "\(end)")
        #expect(await asked.count == 1 && strong.calls[0].contains { if case .note(let s) = $0 { s.contains("take over") } else { false } })
    }
    @Test func whoOnlyLooksIsRelievedToo() async {
        let weak = ScriptedModel(Array(repeating: { _ in [.look] }, count: 9)), strong = ScriptedModel([{ _ in [.finished(summary: "ok")] }])
        let runner = TaskRunner(driver: FakeDesktop(items: [.init("Link", "Next")]), model: weak, policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in false }, limits: LimitTests.fast { _ in }, relief: { strong })
        #expect(await runner.run("x") == .completed("ok") && weak.calls.count == 4)
    }

    @Test func aDisabledControlIsRefusedWithTheReason() async {
        let desk = FakeDesktop(items: [.init("Button", "Save")])
        await desk.configure { $0.items[0].isEnabled = false }
        let model = ScriptedModel([{ h in [.action(.click(h.find("Save")))] }, { h in
            #expect(h.contains { $0 == .result(.click(h.dropLast(2).last { if case .observation = $0 { true } else { false } }.flatMap { if case .observation(let s) = $0 { s.elements.first.map { .element($0.id) } } else { nil } }!), .failed("that control is disabled")) })
            return [.finished(summary: "It cannot be saved.")]
        }])
        #expect(await TaskRunnerTests.runner(desk, model).run("save it") == .completed("It cannot be saved."))
        #expect(await desk.performed.isEmpty)
    }
}
