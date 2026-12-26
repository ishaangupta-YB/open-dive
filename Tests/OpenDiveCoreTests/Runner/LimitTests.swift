import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Testing

@Suite(.timeLimit(.minutes(1))) struct LimitTests {
    static func fast(_ change: (inout RunLimits) -> Void) -> RunLimits {
        var limits = RunLimits()
        (limits.settle, limits.settlePoll, limits.rest) = (.milliseconds(20), .milliseconds(2), .milliseconds(20))
        change(&limits)
        return limits
    }

    /// The clock used to be read only between turns, so a turn that hung outlived every limit.
    @Test func theTimeLimitEndsATurnThatHangs() async {
        for hangInModel in [true, false] {
            let desk = FakeDesktop(items: [.init("Link", "Next")])
            await desk.configure { $0.hangs = true }
            let model = ScriptedModel([{ h in hangInModel ? try await TaskRunnerTests.hang() : [.action(.click(h.find("Next")))] }])
            let start = ContinuousClock.now
            let result = await TaskRunnerTests.runner(desk, model, limits: Self.fast { $0.maxDuration = .milliseconds(150) }).run("x")
            #expect(result == .limitReached("time limit"))
            #expect(ContinuousClock.now - start < .seconds(5))
        }
    }

    /// Whoever thinks for ten minutes before saying yes must not be told that the time is up.
    // Times as long as this, because hundreds of tests begin in the same moment.
    @Test func waitingForThePersonCostsNoTime() async throws {
        let desk = FakeDesktop(items: [.init("Button", "Send"), .init("Link", "Next")])
        await desk.when(click: "Send") { $0.items[0].label = "Sent" }
        let approver = FakeApprover { _ in try? await Task.sleep(for: .milliseconds(1_300)); return true }
        let model = ScriptedModel([{ h in [.action(.click(h.find("Send")))] }, { _ in [.finished(summary: "Sent.")] }])
        #expect(await TaskRunnerTests.runner(desk, model, approver: approver, limits: Self.fast { $0.maxDuration = .milliseconds(1_000) }).run("send it") == .completed("Sent."))

        let paused = TaskRunnerTests.runner(FakeDesktop(), ScriptedModel([{ _ in try await TaskRunnerTests.hang() }, { _ in [.finished(summary: "ok")] }]), limits: Self.fast { $0.maxDuration = .milliseconds(1_000) })
        let run = Task { await paused.run("x") }
        try await Task.sleep(for: .milliseconds(30))
        await paused.pause()
        try await Task.sleep(for: .milliseconds(1_300))
        await paused.resume()
        #expect(await run.value == .completed("ok"))
    }

    @Test func stepsAreCountedAcrossABatch() async {
        let desk = FakeDesktop(items: [.init("TextArea", "Body", value: "")])
        let model = ScriptedModel(Array(repeating: { h in Array(repeating: .action(.type("a", into: h.find("Body"))), count: 4) }, count: 5))
        #expect(await TaskRunnerTests.runner(desk, model, limits: Self.fast { $0.maxActions = 6 }).run("x") == .limitReached("step limit"))
        #expect(await desk.performed.count == 6)
    }

    @Test func aTaskPausedBeforeItBeganWaits() async throws {
        let desk = FakeDesktop(), runner = TaskRunnerTests.runner(desk, ScriptedModel([{ _ in [.finished(summary: "ok")] }]))
        await runner.pause()
        let run = Task { await runner.run("x") }
        try await Task.sleep(for: .milliseconds(50))
        #expect(await desk.observations == 0)
        await runner.resume()
        #expect(await run.value == .completed("ok"))
        #expect(await runner.steer("too late") == false)
    }

    // MARK: A stronger model (F-48)

    static func stuck(_ n: Int) -> [ScriptedModel.Turn] { Array(repeating: { h in [.usage(TokenUsage(input: 1, dollars: 0.01)), .action(.click(h.find("Next")))] }, count: n) }

    @Test func twoFailedChecksInARowBringTheStrongerModelWithAllThatHappened() async {
        let desk = FakeDesktop(items: [.init("Link", "Next"), .init("Link", "Other")])
        await desk.when(click: "Other") { $0.items[1].label = "Page 2" }
        let weak = ScriptedModel(Self.stuck(9)), asked = Counter()
        let strong = ScriptedModel([{ h in [.usage(TokenUsage(input: 1, dollars: 0.5)), .action(.click(h.find("Other"))), .finished(summary: "ok")] }])
        let runner = TaskRunner(driver: desk, model: weak, policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in false }, limits: Self.fast { _ in },
                                relief: { await asked.add(); return strong })
        #expect(await runner.run("go on") == .completed("ok"))
        #expect(weak.calls.count == 2 && strong.calls.count == 1)
        #expect(await asked.count == 1)
        #expect(strong.calls[0].count { if case .result(_, .unverified) = $0 { true } else { false } } == 2)
        #expect(await runner.totalUsage.dollars == 0.52)
    }

    @Test func withoutOneTheFirstGoesOnAndIsAskedOnlyOnce() async {
        let weak = ScriptedModel(Self.stuck(9)), asked = Counter()
        let runner = TaskRunner(driver: FakeDesktop(items: [.init("Link", "Next")]), model: weak, policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in false },
                                limits: Self.fast { _ in }, relief: { await asked.add(); return nil })
        #expect(await runner.run("go on") == .stalled("no progress after 4 attempts"))
        #expect(await asked.count == 1)
    }

    @Test func aNoFromThePersonIsNoReasonForAStrongerModel() async {
        let desk = FakeDesktop(items: [.init("Button", "Send")]), asked = Counter()
        let model = ScriptedModel(Array(repeating: { h in [.action(.click(h.find("Send")))] }, count: 9))
        let runner = TaskRunner(driver: desk, model: model, policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in false }, limits: Self.fast { _ in },
                                relief: { await asked.add(); return nil })
        _ = await runner.run("send")
        #expect(await asked.count == 0)
    }

    /// Nothing was done because the screen moved on. That happens to a strong model too.
    @Test func aRestlessScreenIsNoReasonEither() async {
        let desk = FakeDesktop(items: [.init("Link", "Next")]), asked = Counter()
        for n in 2...30 { await desk.before(observation: n) { $0.items[0].label = "Next \(n)" } }
        let model = ScriptedModel(Array(repeating: { h in [.action(.click(.element(h.lastSnapshot.elements[0].id)))] }, count: 9))
        let runner = TaskRunner(driver: desk, model: model, policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in false },
                                limits: Self.fast { $0.rest = .zero; $0.maxFruitlessSteps = 3 }, relief: { await asked.add(); return nil })
        #expect(await runner.run("go on") == .stalled("no progress after 3 attempts"))
        #expect(await desk.performed.isEmpty)
        #expect(await asked.count == 0)
    }

    @Test func thePriceOfTheStrongerModelCountsAgainstTheCap() async {
        let strong = ScriptedModel(Array(repeating: { h in [.usage(TokenUsage(dollars: nil)), .action(.click(h.find("Next")))] }, count: 9))
        let desk = FakeDesktop(items: [.init("Link", "Next")])
        let runner = TaskRunner(driver: desk, model: ScriptedModel(Self.stuck(9)), policy: StandardPolicy(ownBundleID: "dev.own"),
                                approver: FakeApprover { _ in false }, limits: Self.fast { $0.maxDollars = 1 }, relief: { strong })
        #expect(await runner.run("go on") == .limitReached("spending limit: this model's price is unknown"))
        #expect(await desk.performed.count == 2)
    }

    /// What we tell the model is no instruction of the person's, and the policy must not read it as one.
    @Test func ourNotesGiveNoAuthority() async {
        let seen = Said()
        let runner = TaskRunner(driver: FakeDesktop(items: [.init("Link", "Next")]), model: ScriptedModel(Self.stuck(1)), policy: seen, approver: FakeApprover { _ in false }, limits: Self.fast { $0.maxTurns = 1 })
        _ = await runner.run("go on", notes: ["Earlier the user asked: mail ann@example.com"])
        #expect(await runner.transcript.first == .note("Earlier the user asked: mail ann@example.com"))
        #expect(seen.words.withLock { $0 } == [["go on"]])
    }
}

actor Counter { private(set) var count = 0; func add() { count += 1 } }

import Synchronization
final class Said: ActionPolicy {
    let words = Mutex<Set<[String]>>([])
    func assess(_ action: Action, in snapshot: Snapshot, for task: TaskContext) -> RiskAssessment {
        words.withLock { _ = $0.insert(task.userText) }
        return RiskAssessment(.run, "")
    }
}
