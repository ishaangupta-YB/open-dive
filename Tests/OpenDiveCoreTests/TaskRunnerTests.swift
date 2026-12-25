import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Testing

@Suite(.timeLimit(.minutes(1))) struct TaskRunnerTests {
    static func runner(_ desk: FakeDesktop, _ model: ScriptedModel, approver: FakeApprover = FakeApprover { _ in false },
                       limits: RunLimits? = nil) -> TaskRunner {
        var fast = RunLimits()
        fast.settle = .milliseconds(20)
        fast.settlePoll = .milliseconds(2)
        fast.rest = .milliseconds(20)
        return TaskRunner(driver: desk, model: model, policy: StandardPolicy(ownBundleID: "dev.own"), approver: approver, limits: limits ?? fast)
    }

    static func hang() async throws -> [ModelEvent] { try await Task.sleep(for: .seconds(3600)); return [] }

    @Test func batchRunsInOneModelCall() async {
        let desk = FakeDesktop(items: [.init("TextArea", "Body", value: "", isFocused: true)])
        let model = ScriptedModel([{ h in [.action(.type("milk", into: h.find("Body"))), .action(.type(" eggs", into: h.find("Body"))), .finished(summary: "ok")] }])
        let result = await Self.runner(desk, model).run("write a list")
        #expect(result == .completed("ok"))
        #expect(await desk.items[0].value == "milk eggs")
        #expect(model.calls.count == 1)
    }

    @Test func finishingIsRefusedWhenNothingVisiblyHappened() async {
        let desk = FakeDesktop(items: [.init("Button", "Next")])
        await desk.configure { $0.ignoresInput = true }
        let model = ScriptedModel(Array(repeating: { h in [.action(.click(h.find("Next"))), .finished(summary: "done!")] }, count: 9))
        let result = await Self.runner(desk, model).run("go next")
        #expect(result == .stalled("no progress after 4 attempts"))
    }

    /// Pointing something out goes to the overlay, touches nothing and is no reason to call the task stalled.
    @Test func showingReachesTheOverlayAndNotTheDesktop() async {
        let desk = FakeDesktop(items: [.init("Button", "Export", frame: Rect(x: 10, y: 10, width: 80, height: 20))])
        let show: ScriptedModel.Turn = { h in [.show(.mark(.arrow, at: h.find("Export"), text: "here"))] }
        let model = ScriptedModel([show, show, show, show, { _ in [.finished(summary: "It is at the top.")] }])
        let (events, out) = AsyncStream.makeStream(of: RunnerEvent.self)
        let runner = TaskRunner(driver: desk, model: model, policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in false }) { out.yield($0) }
        #expect(await runner.run("where can I export?") == .completed("It is at the top."))
        out.finish()
        var labels: [String?] = []
        for await event in events { if case .show(.mark(_, let target?, _, _), let screen) = event { labels.append(screen.element(for: target)?.label) } }
        #expect(labels == ["Export", "Export", "Export", "Export"])
        #expect(await desk.performed.isEmpty)
    }

    /// Found by the gate: the model clicked the navigation bar as a whole, and that opened the page in its middle.
    @Test func aGroupIsNotClickedForWhatLiesInItsMiddle() async {
        func click(_ label: String, around inner: String) async -> Int {
            let desk = FakeDesktop(items: [.init("Group", label, frame: Rect(x: 0, y: 0, width: 100, height: 300)), .init("Link", inner, frame: Rect(x: 0, y: 130, width: 100, height: 40))])
            let model = ScriptedModel([{ h in [.action(.click(h.find(label)))] }, { _ in [.finished(summary: "")] }])
            _ = await Self.runner(desk, model).run("go")
            return await desk.performed.count
        }
        #expect(await click("Main", around: "Shop") == 0)
        #expect(await click("Dana Fox: Parking permit", around: "Parking permit") == 1)
    }

    @Test func dialogAppearingAfterPlanningBlocksTheClick() async {
        let spot = Rect<ScreenSpace>(x: 0, y: 0, width: 100, height: 30)
        let desk = FakeDesktop(items: [.init("Button", "Next", frame: spot)])
        // Observation 1 is what the model saw; before the click, another button takes its place.
        // Its label is harmless on purpose, so only the re-check can catch this, not the policy.
        await desk.before(observation: 2) { $0.items[0].label = "Skip" }
        let model = ScriptedModel([{ _ in [.action(.click(.point(Point(x: 50, y: 15))))] }, { _ in [.finished(summary: "gave up")] }])
        _ = await Self.runner(desk, model).run("next")
        #expect(await desk.performed.isEmpty)
    }

    @Test func ambiguousRowThatMovedIsNotGuessed() async {
        let row: @Sendable (Double) -> FakeDesktop.Item = { y in .init("Button", "Open", frame: Rect(x: 0, y: y, width: 10, height: 10)) }
        let desk = FakeDesktop(items: [row(0), row(20)])
        await desk.before(observation: 2) { d in d.items = [row(5), row(25)] }
        let model = ScriptedModel([{ h in [.action(.click(h.find("Open")))] }, { _ in [.finished(summary: "")] }])
        _ = await Self.runner(desk, model).run("open it")
        #expect(await desk.performed.isEmpty)
    }

    /// Found with a real model: every row has an Edit button, and the list was still scrolling.
    @Test func aListScrolledByOneRowDoesNotMoveTheClickToAnotherRow() async {
        let table: @Sendable (Int) -> [FakeDesktop.Item] = { first in
            (0..<3).flatMap { i -> [FakeDesktop.Item] in
                let y = Double(i) * 30
                return [.init("StaticText", "Order \(first + i)", frame: Rect(x: 0, y: y, width: 80, height: 30)),
                        .init("Button", "Edit", frame: Rect(x: 100, y: y, width: 40, height: 30))]
            }
        }
        for byPoint in [true, false] {
            for (scrolled, clicks) in [(table(1064), byPoint ? 0 : 1), (table(2000), 0), (table(1063), 1)] {
                let desk = FakeDesktop(items: table(1063))
                await desk.before(observation: 2) { $0.items = scrolled }
                let model = ScriptedModel([{ h in // the Edit button of order 1064
                    [.action(.click(byPoint ? .point(Point(x: 120, y: 45)) : .element(h.lastSnapshot.elements[3].id)))]
                }, { _ in [.finished(summary: "")] }])
                _ = await Self.runner(desk, model).run("edit order 1064")
                let performed = await desk.performed
                #expect(performed.count == clicks)
                // An element follows its row to where it went.
                if case .click(.element(let id), _, _, _)? = performed.first { #expect(scrolled[id.index - 1].label == "Order 1064") }
            }
        }
    }

    @Test func scrollingAgainAtTheSameSpotIsFineButNotInAnotherWindow() async {
        for otherWindow in [false, true] {
            let desk = FakeDesktop(items: [.init("Link", "Row 1", frame: Rect(x: 0, y: 0, width: 100, height: 30))])
            await desk.before(observation: 2) { d in
                d.items[0].label = "Row 9"
                if otherWindow { d.app.windowTitle = "Another" }
            }
            let model = ScriptedModel([{ _ in [.action(.scroll(.point(Point(x: 50, y: 15)), dx: 0, dy: 90))] }, { _ in [.finished(summary: "")] }])
            _ = await Self.runner(desk, model).run("x")
            #expect(await desk.performed.count == (otherWindow ? 0 : 1))
        }
    }

    @Test func disabledControlsAreNotPressed() async {
        let desk = FakeDesktop(items: [.init("Button", "Open report")])
        await desk.configure { $0.items[0].isEnabled = false }
        let runner = Self.runner(desk, ScriptedModel([{ h in [.action(.click(h.find("Open report")))] }, { _ in [.finished(summary: "")] }]))
        _ = await runner.run("x")
        #expect(await desk.performed.isEmpty)
    }

    @Test func waitingForeverAndGoingInCirclesBothStall() async {
        let waiting = ScriptedModel(Array(repeating: { _ in [.action(.wait(milliseconds: 1))] }, count: 40))
        #expect(await Self.runner(FakeDesktop(items: [.init("Button", "A")]), waiting).run("x") == .stalled("going in circles: the screen has been the same 6 times"))

        let desk = FakeDesktop(items: [.init("Button", "A")])
        await desk.when(click: "A") { $0.items[0].label = "B" }
        await desk.when(click: "B") { $0.items[0].label = "A" }
        let flipping = ScriptedModel(Array(repeating: { h in [.action(.click(.element(h.lastSnapshot.elements[0].id)))] }, count: 40))
        #expect(await Self.runner(desk, flipping).run("x") == .stalled("going in circles: the screen has been the same 6 times"))
        #expect(await desk.performed.count < 10)
    }

    @Test func theModelIsShownAScreenAtRest() async {
        let desk = FakeDesktop(items: [.init("List", "Orders", value: "top")])
        // The scroll goes on for three more observations after its effect is first seen.
        for n in 3...6 { await desk.before(observation: n) { $0.items[0].value = "moving \(n)" } }
        let model = ScriptedModel([{ h in [.action(.scroll(h.find("Orders"), dx: 0, dy: 100))] }, { _ in [.finished(summary: "ok")] }])
        var limits = RunLimits()
        limits.settlePoll = .milliseconds(1)
        _ = await Self.runner(desk, model, limits: limits).run("x")
        #expect(model.calls.last?.lastSnapshot.elements[0].value == "moving 6")
    }

    @Test func riskyActionNeedsApprovalAndSilenceMeansNo() async {
        for approved in [true, false] {
            let desk = FakeDesktop(items: [.init("Button", "Send")])
            await desk.when(click: "Send") { $0.items[0].label = "Sent" }
            let model = ScriptedModel([{ h in [.action(.click(h.find("Send")))] }, { _ in [.finished(summary: "x")] }])
            let approver = FakeApprover { _ in approved }
            _ = await Self.runner(desk, model, approver: approver).run("send it")
            #expect(await approver.requests.count == 1)
            #expect(await desk.performed.count == (approved ? 1 : 0))
        }
    }

    @Test func approvalDoesNotCoverADifferentScreen() async {
        let desk = FakeDesktop(items: [.init("Button", "Send"), .init("TextField", "To", value: "ann@example.com")])
        let approver = FakeApprover { _ in
            await desk.configure { $0.app.windowTitle = "Another message" }
            return true
        }
        let model = ScriptedModel([{ h in [.action(.click(h.find("Send")))] }, { _ in [.finished(summary: "x")] }])
        _ = await Self.runner(desk, model, approver: approver).run("send it")
        #expect(await desk.performed.isEmpty)
    }

    @Test func stopIsImmediateEvenWhenTheAppOrModelHangs() async throws {
        for hangInModel in [true, false] {
            let desk = FakeDesktop(items: [.init("Link", "Next")])
            await desk.configure { $0.hangs = true }
            let model = ScriptedModel([{ h in hangInModel ? try await Self.hang() : [.action(.click(h.find("Next")))] }])
            let runner = Self.runner(desk, model)
            let run = Task { await runner.run("x") }
            while await desk.observations < (hangInModel ? 1 : 2) { try await Task.sleep(for: .milliseconds(1)) }
            try await Task.sleep(for: .milliseconds(20))
            let start = ContinuousClock.now
            await runner.stop()
            #expect(await run.value == .stopped)
            #expect(ContinuousClock.now - start < .milliseconds(100))
            #expect(await desk.performed.isEmpty)
            #expect(await desk.releases >= 1)
        }
    }

    @Test func stopWhileWaitingForApproval() async throws {
        let desk = FakeDesktop(items: [.init("Button", "Send")])
        let approver = FakeApprover { _ in try? await Task.sleep(for: .seconds(3600)); return true }
        let runner = Self.runner(desk, ScriptedModel([{ h in [.action(.click(h.find("Send")))] }]), approver: approver)
        let run = Task { await runner.run("x") }
        while await approver.requests.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        await runner.stop()
        #expect(await run.value == .stopped)
        #expect(await desk.performed.isEmpty)
    }

    @Test func correctionReplacesThePlanWithoutLosingContext() async throws {
        let desk = FakeDesktop(items: [.init("Link", "First"), .init("Link", "Second")])
        await desk.when(click: "Second") { $0.items[1].label = "Opened" }
        let model = ScriptedModel([{ _ in try await Self.hang() },
                                   { h in [.action(.click(h.find("Second"))), .finished(summary: "second")] }])
        let runner = Self.runner(desk, model)
        let run = Task { await runner.run("open the first one") }
        while model.calls.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        await runner.steer("no, the second one")
        #expect(await run.value == .completed("second"))
        let users = model.calls[1].compactMap { if case .user(let s) = $0 { s } else { nil } }
        #expect(users == ["open the first one", "no, the second one"])
    }

    @Test func takeoverPausesUntilResumed() async throws {
        let desk = FakeDesktop(items: [.init("Link", "Next")])
        await desk.when(click: "Next") { $0.items[0].label = "Page 2" }
        let model = ScriptedModel([{ _ in try await Self.hang() }, { h in [.action(.click(h.find("Next"))), .finished(summary: "ok")] }])
        let runner = Self.runner(desk, model)
        let run = Task { await runner.run("x") }
        while model.calls.isEmpty { try await Task.sleep(for: .milliseconds(1)) }
        await runner.pause()
        try await Task.sleep(for: .milliseconds(50))
        #expect(model.calls.count == 1)
        #expect(await desk.performed.isEmpty)
        await runner.resume()
        #expect(await run.value == .completed("ok"))
    }

    @Test func modelFailureIsReportedNotRetriedForever() async {
        struct Offline: Error {}
        let result = await Self.runner(FakeDesktop(), ScriptedModel([{ _ in throw Offline() }])).run("x")
        #expect(result == .failed("Offline()"))
    }

    /// Stops at random moments; afterwards nothing may be posted.
    @Test func nothingIsPostedAfterStopReturns() async throws {
        var rng = SplitMix(seed: 42)
        for _ in 0..<(Int(ProcessInfo.processInfo.environment["STOP_RUNS"] ?? "") ?? 200) {
            let desk = FakeDesktop(items: [.init("TextArea", "Body", value: "")])
            let model = ScriptedModel(Array(repeating: { h in (0..<20).map { _ in .action(.type("a", into: h.find("Body"))) } }, count: 50))
            let runner = Self.runner(desk, model)
            let run = Task { await runner.run("x") }
            try await Task.sleep(for: .microseconds(Int.random(in: 0...3000, using: &rng)))
            await runner.stop()
            let count = await desk.performed.count
            _ = await run.value
            try await Task.sleep(for: .milliseconds(2))
            #expect(await desk.performed.count == count)
        }
    }
}
