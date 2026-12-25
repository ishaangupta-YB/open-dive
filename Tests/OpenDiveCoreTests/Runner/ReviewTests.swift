import OpenDiveTestKit
import Testing
@testable import OpenDiveCore

/// Found by the review of P2-D.
@Suite(.timeLimit(.minutes(1))) struct ReviewTests {
    /// The hand comes back in the instant after "go on", before the task has taken its next breath.
    @Test func aPauseRightAfterGoingOnHolds() async throws {
        let desk = FakeDesktop(), runner = TaskRunnerTests.runner(desk, ScriptedModel([{ _ in [.finished(summary: "ok")] }]))
        await runner.pause()
        let run = Task { await runner.run("x") }
        try await Task.sleep(for: .milliseconds(30))
        await runner.goOnAndPause()
        try await Task.sleep(for: .milliseconds(50))
        #expect(await desk.observations == 0)
        await runner.resume()
        #expect(await run.value == .completed("ok"))
    }

    /// Sheets seldom have a name. Return in the first brings a second one, which nobody has looked at.
    @Test func anotherDialogWithoutANameIsNewToo() async {
        @Sendable func text(_ s: String) -> UIElement { UIElement(id: .init(generation: 0, index: 0), role: "StaticText", label: s) }
        let sheet = UIElement(id: .init(generation: 0, index: 0), role: "Sheet")
        for next in [[sheet, text("Rename"), sheet, text("The name is taken")], [sheet, text("The name is taken")]] {
            let form = FocusTests.Form()
            await form.set { $0.extra = [sheet, text("Rename")]; $0.onReturn = { $0.extra = next } }
            _ = await FocusTests.run(form, [.type("Ann"), .key(.enter), .key(.enter)])
            #expect(await form.performed == [.type("Ann"), .key(.enter)], "\(next.count)")
        }
        // The same sheet is no obstacle.
        let form = FocusTests.Form()
        await form.set { $0.extra = [sheet, text("Rename")] }
        _ = await FocusTests.run(form, [.type("Ann"), .key(.tab), .type("Lee")])
        #expect(await form.performed.count == 3)
    }

    /// The yes was to a question that a spoken word could answer. Afterwards the same step needs a real click.
    @Test func aYesDoesNotCoverAStricterRule() async {
        struct ByAddress: ActionPolicy {
            func assess(_ action: Action, in snapshot: Snapshot, for task: TaskContext) -> RiskAssessment { .init(snapshot.app.url == nil ? .confirm : .confirmPhysically, "x") }
        }
        for changes in [false, true] {
            let desk = FakeDesktop(items: [.init("Button", "Next")])
            let approver = FakeApprover { _ in
                if changes { await desk.configure { $0.app.url = "https://shop.example/checkout" } }
                return .approved(.voice)
            }
            let model = ScriptedModel([{ h in [.action(.click(h.find("Next")))] }, { _ in [.finished(summary: "It was not done.")] }])
            _ = await TaskRunner(driver: desk, model: model, policy: ByAddress(), approver: approver, limits: LimitTests.fast { _ in }).run("x")
            #expect(await desk.performed.count == (changes ? 0 : 1))
        }
    }
}

extension TaskRunner {
    fileprivate func goOnAndPause() async { resume(); await pause() }
}
