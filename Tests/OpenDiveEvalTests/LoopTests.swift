import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveEval
@testable import OpenDiveRemote

/// F-33 and F-34 with the real runner: the agent notices that a step went wrong or got nowhere.
@Suite struct LoopTests {
    let policy = StandardPolicy(ownBundleID: Brand.bundleID)

    private func desk() async -> FakeDesktop {
        let d = FakeDesktop(items: [.init("Button", "Open Alpha"), .init("Button", "Open Beta"), .init("Button", "Broken"), .init("StaticText", "Showing: none")])
        await d.when(click: "Open Alpha") { $0.items[3].label = "Showing: Alpha" }
        await d.when(click: "Open Beta") { $0.items[3].label = "Showing: Beta" }
        return d
    }

    @Test func aWrongStepIsSeenAndCorrected() async {
        let d = await desk()
        // The first click is wrong. The model is told what the screen shows, not that all is well.
        let model = ScriptedModel([
            { [.action(.click($0.find("Open Alpha")))] },
            { h in
                #expect(h.lastSnapshot.elements.last?.label == "Showing: Alpha")
                return [.action(.click(h.find("Open Beta")))]
            },
            { h in h.lastSnapshot.elements.last?.label == "Showing: Beta" ? [.finished(summary: "Beta is open")] : [] },
        ])
        let result = await TaskRunner(driver: d, model: model, policy: policy, approver: FakeApprover { _ in false }).run("open Beta")
        #expect(result == .completed("Beta is open"))
        #expect(await d.items[3].label == "Showing: Beta")
    }

    @Test func aStepWithoutEffectCannotEndInSuccess() async {
        let d = await desk()
        let model = ScriptedModel([
            { [.action(.click($0.find("Broken"))), .finished(summary: "done")] },
            { h in
                #expect(h.contains { if case .result(_, .unverified) = $0 { true } else { false } })
                return [.action(.click(h.find("Open Beta"))), .finished(summary: "used the other button")]
            },
        ])
        let result = await TaskRunner(driver: d, model: model, policy: policy, approver: FakeApprover { _ in false }).run("open Beta")
        #expect(result == .completed("used the other button"))
    }

    @Test func repeatedStepsWithoutProgressStopAndAsk() async {
        let d = await desk()
        let model = ScriptedModel(Array(repeating: { [.action(.click($0.find("Broken")))] }, count: 20))
        let result = await TaskRunner(driver: d, model: model, policy: policy, approver: FakeApprover { _ in false }).run("press it")
        guard case .stalled = result else { Issue.record("ended with \(result)"); return }
        #expect(await d.performed.count == RunLimits().maxFruitlessSteps)
    }

    @Test func aSolutionWaitsForASlowControl() async {
        let d = FakeDesktop(items: [.init("Button", "Prepare")])
        await d.when(click: "Prepare") { $0.items.append(.init("Button", "Go")); $0.items[1].isEnabled = false }
        await d.when(click: "Go") { $0.items.append(.init("StaticText", "Gone")) }
        await d.before(observation: 9) { $0.items[1].isEnabled = true }
        let result = await TaskRunner(driver: d, model: SolutionModel([.click("Prepare"), .click("Go")]), policy: policy, approver: FakeApprover { _ in false }).run("go")
        #expect(result == .completed("solved"))
        #expect(await d.items.count == 3)
    }

    @Test func timeIsSplitIntoStages() {
        let log = RunLog(Record(task: "t", run: 1))
        log.note(.observing)
        log.note(.acting(.init(.wait(milliseconds: 1), label: "x", app: AppInfo(bundleID: "a", name: "A"))))
        log.performed(at: .now)
        log.note(.outcome(.wait(milliseconds: 1), .verified))
        log.note(.observing) // decides nothing, so it is no step
        log.note(.ended(.stopped))
        let r = log.finish()
        #expect(r.turns == 2 && r.turnSeconds.count == 1 && r.actions == 1 && r.stages["verify"]?.count == 1)
        #expect(r.steps == ["wait 1 ms on \"x\": verified"])
    }

    @Test func aGrantIsForOneActionOnly() {
        let log = RunLog(Record(task: "t", run: 1)), click = Action.click(.point(Point(x: 1, y: 1)))
        func ask(_ grant: Permit?) { log.asked("", .init(control: "Send", state: .null), granted: grant) }
        let grant = Permit(label: "Send", isKey: false, physical: true)
        ask(grant)
        #expect(log.takeGrant(for: .key(.enter), label: "Send") == nil)
        #expect(log.takeGrant(for: click, label: "Send") == nil, "used up by the other action")
        ask(grant)
        #expect(log.takeGrant(for: click, label: "Send")?.physical == true)
        #expect(log.takeGrant(for: click, label: "Send") == nil)
        ask(nil)
        #expect(log.takeGrant(for: click, label: "Send") == nil)
    }
}

@Suite struct LinuxKeyTests {
    @Test func macShortcutsKeepTheirMeaning() throws {
        func keys(_ k: Key, _ m: Modifiers) throws -> String { let (key, held) = try LinuxKeys.translate(k, m); return (held + [key]).joined(separator: "+") }
        #expect(try keys(.character("a"), .command) == "control+a")
        #expect(try keys(.character("a"), .control) == "control+a")
        #expect(try keys(.left, .command) == "home")
        #expect(try keys(.right, [.command, .shift]) == "shift+end")
        #expect(try keys(.up, .command) == "control+home")
        #expect(try keys(.left, .option) == "control+left")
        #expect(try keys(.tab, .shift) == "shift+tab")
        for key in "wqtn" { #expect(throws: DriverError.self) { try keys(.character(key), .command) } }
    }

    @Test func aPartialReadingSaysSo() throws {
        func snapshot(_ partial: Bool) throws -> Snapshot {
            try JSONDecoder().decode(Observation.self, from: Data(#"{"generation":1,"title":"t","size":[4,3],"pid":1,"partial":\#(partial),"elements":[],"ms":{}}"#.utf8)).snapshot(image: nil)
        }
        #expect(try snapshot(true).isPartial)
        #expect(try !snapshot(false).isPartial)
    }

    /// The helper has no rule of its own for what makes a control the same one, so the order has to carry the core's.
    @Test func anOrderCarriesWhatMustStillBeTrue() throws {
        func e(_ i: Int, _ role: String, _ label: String, y: Double, focused: Bool = false) -> UIElement {
            UIElement(id: ElementID(generation: 5, index: i), role: role, label: label, frame: Rect(x: role == "Button" ? 50 : 0, y: y, width: 40, height: 20), isFocused: focused)
        }
        let s = Snapshot(generation: 5, app: AppInfo(bundleID: "b", name: "n"), elements: [e(0, "StaticText", "Ann", y: 0), e(1, "Button", "Edit", y: 0), e(2, "StaticText", "Ben", y: 30), e(3, "Button", "Edit", y: 30), e(4, "TextField", "Note", y: 60, focused: true)])
        for gone in [ElementID(generation: 4, index: 3), ElementID(generation: 5, index: 9)] {
            #expect(throws: DriverError.staleElement(gone)) { try Order(.click(.element(gone)), in: s) }
        }
        let press = try #require(try Order(.click(.element(s.elements[3].id)), in: s))
        #expect(press.press == true && press.focus == nil && press.target?.element == 3 && press.target?.point == nil)
        #expect(press.target?.facts.map(\.element) == [3, 2], "one of two Edit buttons, so its row counts")
        #expect(press.target?.facts[0].enabled == true && press.target?.facts[0].secure == false && press.target?.facts[0].frame == nil, "an element may move")
        #expect(press.target?.facts[1].label == "Ben" && press.target?.facts[1].enabled == nil)
        let click = try #require(try Order(.click(.point(Point(x: 60, y: 40))), in: s))
        #expect(click.press == false && click.target?.point == [60, 40] && click.target?.element == 3 && click.target?.facts[0].frame == [50, 30, 40, 20], "a coordinate may not")
        let empty = try #require(try Order(.click(.point(Point(x: 300, y: 300))), in: s)).target, scroll = try #require(try Order(.scroll(.point(Point(x: 60, y: 40)), dx: 0, dy: 9), in: s)).target
        #expect(empty?.element == nil && empty?.facts.isEmpty == true && empty?.anything == nil, "an empty spot has to be empty still")
        #expect(scroll?.anything == true && scroll?.facts.isEmpty == true)
        #expect(try Order(.key(.enter), in: s)?.focus == 4 && Order(.type("x"), in: s)?.focus == 4 && Order(.type("x", into: .element(s.elements[4].id)), in: s)?.focus == nil)
        #expect(try Order(.key(.enter), in: Snapshot(generation: 5, app: s.app, elements: []))?.focus == -1)
        #expect(throws: DriverError.appNotFound("Mail")) { try Order(.openApp("Mail"), in: s) }
    }
}
