import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Testing
@testable import OpenDiveSession

/// "Never ask me" (`Preferences.neverAsks`): what it changes, and what it does not.
@Suite(.timeLimit(.minutes(1))) struct UnaskedTests {
    private static func press(_ label: String, warning: String? = nil) -> ScriptedModel.Turn { { h in [.action(.click(h.find(label)), warning: warning)] } }
    private static let never: @Sendable (inout Preferences) -> Void = { $0.neverAsks = true }

    /// Every press leaves something to see, or the runner would not believe that it worked.
    private func bench(_ label: String, _ turns: [ScriptedModel.Turn], _ change: @escaping @Sendable (inout Preferences) -> Void = never) async -> (bench: Bench, model: ScriptedModel) {
        let bench = Bench(items: [.init("StaticText", "0"), .init("Button", label)], change)
        await bench.desk.when(click: label) { $0.items[0].label += "1" }
        return (bench, bench.model(turns))
    }
    private func wasAsked(_ bench: Bench) -> Bool { bench.shelf.states.withLock { $0.contains { $0.question != nil || $0.phase == .review } } }

    @Test(arguments: ["Send", "Delete", "Pay $40"]) func itGoesAheadWithoutAQuestion(_ label: String) async {
        let (bench, model) = await bench(label, [Self.press(label), finish("Done.")])
        #expect(await bench.run("do it").ending == .completed("Done."))
        #expect(await bench.desk.performed.count == 1 && !wasAsked(bench))
        #expect(await bench.session.records().contains { $0.outcome.hasSuffix(", without asking you") })
        #expect(model.calls.first?.notes.contains(SessionPolicy.unaskedNote) == true)
    }

    @Test func offUnlessTheyChoseIt() async throws {
        #expect(!Preferences().neverAsks)
        #expect(try !JSONDecoder().decode(Preferences.self, from: Data(#"{"neverAsks":"yes"}"#.utf8)).neverAsks)
        var on = Preferences()
        on.neverAsks = true
        #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(on)).neverAsks)
        let (bench, model) = await bench("Send", [Self.press("Send")]) { _ in }
        await bench.session.send(.submit("send it"))
        await bench.until { $0.phase == .review }
        #expect(await bench.desk.performed.isEmpty && model.calls.first?.notes.contains(SessionPolicy.unaskedNote) == false)
        await bench.session.send(.stop)
    }

    @Test func aWarningOfTheServiceIsStillAsked() async {
        let (bench, _) = await bench("Send", [Self.press("Send", warning: "looks like phishing")])
        await bench.session.send(.submit("send it"))
        #expect(await bench.until { $0.phase == .review }.question?.request.warning == "looks like phishing")
        #expect(await bench.desk.performed.isEmpty)
        await bench.session.send(.stop)
    }

    /// No choice opens a terminal or our own windows to the agent.
    @Test(arguments: ["com.apple.Terminal", "dev.own"]) func whatIsNeverDoneStaysSo(_ app: String) async {
        let (bench, _) = await bench("Send", [Self.press("Send"), finish("Could not.")])
        await bench.desk.configure { $0.app = AppInfo(bundleID: app, name: "App", windowTitle: "Window") }
        _ = await bench.run("do it")
        #expect(await bench.desk.performed.isEmpty && !wasAsked(bench))
    }

    @Test func turningItOffCountsFromTheNextStep() async {
        let (bench, _) = await bench("Send", [Self.press("Send"), Self.press("Send")])
        let shelf = bench.shelf
        await bench.desk.when(click: "Send") { $0.items[0].label += "1"; shelf.choices.withLock { $0.neverAsks = false } }
        await bench.session.send(.submit("send it twice"))
        await bench.until { $0.phase == .review }
        #expect(await bench.desk.performed.count == 1)
        await bench.session.send(.stop)
    }

    /// Whoever cannot stop it has not agreed to it either.
    @Test func nothingGoesAheadWhileNobodyCanStopIt() async {
        let (bench, _) = await bench("Send", [])
        let watcher = bench.watcher
        _ = bench.model([{ h in watcher.state.withLock { $0.sees = false }; return [.action(.click(h.find("Send")))] }])
        await bench.session.send(.submit("send it"))
        await bench.until { $0.phase == .paused(.interrupted) }
        #expect(await bench.desk.performed.isEmpty)
        await bench.session.send(.stop)
    }

    // MARK: Three choices

    @Test func theDefaultAsksOnlyWhatMatters() async {
        #expect(Preferences().approvals == .important)
        // An unclear spot goes ahead, a message does not.
        let (bench, model) = await bench("Send", [{ _ in [.action(.click(.element(ElementID(generation: 0, index: 99))))] }, Self.press("Send")]) { _ in }
        await bench.session.send(.submit("send it"))
        await bench.until { $0.phase == .review }
        #expect(bench.last.question?.request.targetLabel == "Send" && model.calls.first?.notes.contains(SessionPolicy.unaskedNote) == false)
        await bench.session.send(.stop)
    }

    @Test func aButtonWithoutANameDependsOnTheChoice() async {
        for (choice, asks) in [(Preferences.Approvals.important, false), (.everything, true), (.never, false)] {
            let (bench, _) = await bench("", [Self.press(""), finish("Done.")]) { $0.approvals = choice }
            await bench.session.send(.submit("press it"))
            await bench.until { $0.phase == .review || !$0.hasTask }
            #expect(wasAsked(bench) == asks, "\(choice)")
            #expect(await bench.desk.performed.count == (asks ? 0 : 1), "\(choice)")
            await bench.session.send(.stop)
        }
    }

    /// Whoever had "Never ask me" before keeps it, and whoever had not gets the default.
    @Test func theOldChoiceIsKept() throws {
        func read(_ json: String) throws -> Preferences.Approvals { try JSONDecoder().decode(Preferences.self, from: Data(json.utf8)).approvals }
        #expect(try read(#"{"neverAsks":true}"#) == .never && read(#"{"neverAsks":false}"#) == .important && read("{}") == .important)
        #expect(try read(#"{"approvals":"everything"}"#) == .everything && read(#"{"approvals":"whatever"}"#) == .important)
    }
}
