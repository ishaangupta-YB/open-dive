/// Sees whether the person uses the mouse or keyboard while the agent works. `TakeoverMonitor` on the Mac.
public protocol PersonWatcher: Sendable {
    /// `onSignal` is called from any thread and must return at once. False when their input could not be seen,
    /// and then no task may run.
    func start(onSignal: @escaping @Sendable (TakeoverDetector.Signal) -> Void) -> Bool
    func stop()
    /// They started or resumed a task.
    func begin()
    /// Whether the agent may go on without being asked, after they took over.
    func mayResume(after tier: RiskTier, sameApp: Bool) -> Bool
    /// False when input could be missed.
    var isWatching: Bool { get }
}
