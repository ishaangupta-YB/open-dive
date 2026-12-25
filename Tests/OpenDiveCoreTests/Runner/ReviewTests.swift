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
}

extension TaskRunner {
    fileprivate func goOnAndPause() async { resume(); await pause() }
}
