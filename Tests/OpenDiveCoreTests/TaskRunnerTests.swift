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
