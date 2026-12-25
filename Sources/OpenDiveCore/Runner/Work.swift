import Synchronization

/// Runs whatever may hang, such as a driver, a model or a person's answer, so that a stop never waits for it.
///
/// Cancelling the turn alone is not enough: for an instant the work exists and the turn is not yet waiting for it,
/// and an action would slip out after a stop. So whoever cancels the turn calls `cancelAll` right after it.
final class Work: Sendable {
    private struct State { var next = 0, cancel: [Int: @Sendable () -> Void] = [:] }
    private let state = Mutex(State())

    func cancelAll() { for cancel in state.withLock({ Array($0.cancel.values) }) { cancel() } }

    /// Returns as soon as the turn is cancelled, even if `work` is stuck inside a hung app.
    func run<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) async throws -> T {
        let (stream, out) = AsyncThrowingStream.makeStream(of: T.self)
        // Checked and entered in one step, so a stop sees either no work or all of it.
        let id = try state.withLock { state in
            try Task.checkCancellation()
            let task = Task {
                do { out.yield(try await work()); out.finish() } catch { out.finish(throwing: error) }
            }
            out.onTermination = { if case .cancelled = $0 { task.cancel() } }
            state.next += 1
            state.cancel[state.next] = { task.cancel() }
            return state.next
        }
        defer { state.withLock { $0.cancel[id] = nil } }
        for try await value in stream {
            try Task.checkCancellation()
            return value
        }
        throw CancellationError()
    }
}
