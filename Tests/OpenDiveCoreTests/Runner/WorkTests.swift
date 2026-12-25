import Testing
@testable import OpenDiveCore

@Suite(.timeLimit(.minutes(1))) struct WorkTests {
    /// For an instant the work runs and the turn is not waiting for it yet, so that cancelling the turn would not
    /// reach it. A stop has to reach the work itself.
    @Test func aStopReachesTheWorkAndNotOnlyTheTurn() async {
        let work = Work(), (started, out) = AsyncStream.makeStream(of: Void.self)
        let turn = Task { try await work.run { out.yield(); try await Task.sleep(for: .seconds(3600)) } }
        for await _ in started { break }
        work.cancelAll()
        await #expect(throws: CancellationError.self) { try await turn.value }
    }

    @Test func nothingBeginsInATurnThatWasCancelled() async {
        let work = Work()
        let turn = Task { () -> Bool in
            while !Task.isCancelled { await Task.yield() }
            return (try? await work.run { true }) ?? false
        }
        turn.cancel()
        #expect(await turn.value == false)
    }
}
