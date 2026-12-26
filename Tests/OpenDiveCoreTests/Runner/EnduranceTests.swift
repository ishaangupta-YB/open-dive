import Foundation
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveCore

/// What must not end a task, and what must.
@Suite(.timeLimit(.minutes(1))) struct EnduranceTests {
    /// Fails some looks, and tells which kind of error.
    private struct Flaky: DesktopDriver {
        let base: FakeDesktop, error: @Sendable (Int) -> (any Error)?
        let looks = Counter()
        final class Counter: Sendable { let n = Mutex(0) }
        func observe(_ detail: ObservationDetail) async throws -> Snapshot {
            let n = looks.n.withLock { $0 += 1; return $0 }
            if let error = error(n) { throw error }
            return try await base.observe(detail)
        }
        func perform(_ action: Action, in snapshot: Snapshot) async throws { try await base.perform(action, in: snapshot) }
        func releaseAll() async { await base.releaseAll() }
    }
    private struct Glitch: Error {}
    private struct Down: ModelFailure { var mayWorkElsewhere: Bool }

    private func run(_ driver: any DesktopDriver, _ model: ScriptedModel, relief: (@Sendable () async -> (any ModelClient)?)? = nil) async -> TaskResult {
        await TaskRunner(driver: driver, model: model, policy: StandardPolicy(ownBundleID: "dev.own"), approver: FakeApprover { _ in false }, limits: LimitTests.fast { _ in }, relief: relief).run("x")
    }

    @Test func aLookThatFailsIsTriedAgain() async {
        let desk = FakeDesktop(items: [.init("Link", "Next")])
        let flaky = Flaky(base: desk) { [1, 2, 4].contains($0) ? DriverError.unsupported("no app in front") : nil }
        await desk.when(click: "Next") { $0.items[0].label = "Two" }
        #expect(await run(flaky, ScriptedModel([{ h in [.action(.click(h.find("Next")))] }, { _ in [.finished(summary: "ok")] }])) == .completed("ok"))
        #expect(await desk.performed.count == 1)
    }

    @Test func butNotForEverAndNotForAPermission() async {
        let blind = Flaky(base: FakeDesktop()) { _ in Glitch() }
        guard case .failed = await run(blind, ScriptedModel([])) else { Issue.record("it went on blind"); return }
        #expect(blind.looks.n.withLock { $0 } == 4)
        let locked = Flaky(base: FakeDesktop()) { _ in DriverError.permissionLost("Accessibility") }
        guard case .failed = await run(locked, ScriptedModel([])) else { Issue.record("it went on without permission"); return }
        #expect(locked.looks.n.withLock { $0 } == 1)
    }

    @Test func anotherModelGoesOnWhenTheFirstIsDown() async {
        let desk = FakeDesktop(items: [.init("Link", "Next")]), second = ScriptedModel([{ _ in [.finished(summary: "ok")] }])
        #expect(await run(desk, ScriptedModel([{ _ in throw Down(mayWorkElsewhere: true) }])) { second } == .completed("ok"))
        #expect(second.calls.first?.contains { if case .user("x") = $0 { true } else { false } } == true, "it knows what was asked")
        for (error, relief) in [(Down(mayWorkElsewhere: false), true), (Down(mayWorkElsewhere: true), false)] {
            let result = await run(FakeDesktop(), ScriptedModel([{ _ in throw error }])) { relief ? ScriptedModel([{ _ in [.finished(summary: "ok")] }]) : nil }
            if case .failed = result { continue }
            Issue.record("\(error) \(relief): \(result)")
        }
        // The second is down too: then it is over, and not asked for ever.
        guard case .failed = await run(FakeDesktop(), ScriptedModel([{ _ in throw Down(mayWorkElsewhere: true) }]), relief: { ScriptedModel([{ _ in throw Down(mayWorkElsewhere: true) }]) }) else { Issue.record("no end"); return }
    }

    /// A counter on the page makes every screen a new one, so nothing else notices.
    @Test func theSameStepForEverEnds() async {
        let desk = FakeDesktop(items: [.init("Link", "Reload"), .init("StaticText", "0")]), count = Mutex(0)
        await desk.when(click: "Reload") { $0.items[1].label = "\(Int($0.items[1].label)! + 1)" }
        let model = ScriptedModel(Array(repeating: { h in count.withLock { $0 += 1 }; return [.action(.click(h.find("Reload")))] }, count: 39))
        guard case .stalled(let why) = await run(desk, model) else { Issue.record("it went on"); return }
        #expect(why.contains("same steps") && count.withLock { $0 } == Rounds.most)
        let told = model.calls.last!.filter { if case .note(let s) = $0 { s.contains("times in a row") } else { false } }
        #expect(told.count == 2)
    }

    @Test func honestRepetitionGoesOn() {
        var rounds = Rounds()
        // Eight pages, each read; then something else.
        for i in 1...8 { #expect(rounds.note(["click Link Next"]) == .fine || i == Rounds.told) }
        #expect(rounds.note(["type name Ann"]) == .fine)
        // A form filled in for different people is no round.
        for i in 0..<30 { #expect(rounds.note(["set Name \(i)", "click Add"]) == .fine) }
        // Two steps in turn are one.
        var back = Rounds(), verdicts: [Rounds.Verdict] = []
        for i in 0..<20 { verdicts.append(back.note([i % 2 == 0 ? "click Back" : "click Link A"])) }
        #expect(verdicts.last == .stuck(10) && verdicts.contains { if case .tell(let s) = $0 { s.contains("2 steps") } else { false } })
        #expect(back.note([]) == .fine)
    }
}
