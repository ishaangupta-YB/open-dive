import Synchronization

/// The time a task may take. Stands still while the person has taken over or is being asked something, because
/// then it is them and not the agent who takes their time.
final class Deadline: Sendable {
    private struct State { var end = ContinuousClock.now, stoppedAt: ContinuousClock.Instant? }
    private let state = Mutex(State())

    func start(_ time: Duration) { state.withLock { $0 = State(end: .now + time) } }

    var isOver: Bool { state.withLock { $0.stoppedAt == nil && .now > $0.end } }

    func hold() { state.withLock { $0.stoppedAt = $0.stoppedAt ?? .now } }
    func goOn() {
        state.withLock { s in
            if let since = s.stoppedAt { s.end += .now - since }
            s.stoppedAt = nil
        }
    }

    /// Returns when the time is up. Throws when the waiting itself is cancelled.
    func passes() async throws {
        while !isOver {
            let (end, isHeld) = state.withLock { ($0.end, $0.stoppedAt != nil) }
            try await Task.sleep(for: isHeld ? .milliseconds(100) : max(.milliseconds(1), end - .now))
        }
    }
}
