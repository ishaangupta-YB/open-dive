import OpenDiveCore
import Synchronization

/// `TakeoverMonitor` as a session uses it: a new one for every start, because access may have changed since.
public final class MacWatcher: PersonWatcher {
    private let monitor = Mutex<TakeoverMonitor?>(nil)
    public init() {}

    public func start(onSignal: @escaping @Sendable (TakeoverDetector.Signal) -> Void) -> Bool {
        let new = TakeoverMonitor(onSignal: onSignal), works = new.start()
        monitor.withLock { old in
            old?.stop()
            old = works ? new : nil
        }
        return works
    }

    public func stop() { monitor.withLock { $0?.stop(); $0 = nil } }
    public func begin() { monitor.withLock { $0?.begin() } }
    public func mayResume(after tier: RiskTier, sameApp: Bool) -> Bool { monitor.withLock { $0?.mayResume(after: tier, sameApp: sameApp) ?? false } }
    public var isWatching: Bool { monitor.withLock { $0?.isWatching ?? false } }
}
