import CoreGraphics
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

/// Those of our windows that take clicks. The app says which they are; the monitor and the driver ask on their own
/// threads. The overlay is not among them, because clicks go through it.
///
/// The driver has to ask before it looks for what is at a point: macOS answers a question about our own window inside
/// our process, on the thread that asked, and accessibility off the main thread ends the app.
public final class OwnWindows: Sendable {
    public static let shared = OwnWindows()
    private let state = Mutex((windows: Set<UInt32>(), keyboard: false))
    public init() {}

    public func set(_ windows: Set<UInt32>, haveKeyboard: Bool) { state.withLock { $0 = (windows, haveKeyboard) } }
    var haveKeyboard: Bool { state.withLock { $0.keyboard } }

    /// Whether a click there reaches one of them, and not something above it.
    public func contain(_ p: CGPoint) -> Bool {
        let ours = state.withLock { $0.windows }, p = Point<ScreenSpace>(x: p.x, y: p.y)
        guard !ours.isEmpty else { return false }
        // Above everything there are see-through sheets as large as the screen: the pointer, the Dock, other overlays.
        return WindowServer.windows().first { $0.frame.contains(p) && (ours.contains($0.id) || $0.hidesWhatIsBehind) }.map { ours.contains($0.id) } ?? false
    }
}

public enum PersonInput {
    /// Whether an event came from a real mouse, trackpad or keyboard. The window server writes the sending process into
    /// every event a program posts, whatever the program claimed, and leaves it empty for hardware. So this also
    /// refuses other programs, screen sharing and remote desktops, not only our own events.
    ///
    /// One hole: a program with an active event tap, which needs Accessibility, may change events in flight and so blank
    /// the field in one of its own. Nothing in the event shows it, and the counters of `CGEventSource` count it as real.
    public static func isHardware(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventSourceUnixProcessID) == 0
            && event.getIntegerValueField(.eventSourceStateID) == Int64(CGEventSourceStateID.hidSystemState.rawValue)
            && event.getIntegerValueField(.eventSourceUserData) != InputPoster.tag
    }

    /// Whether the agent posted it.
    public static func isOurs(_ event: CGEvent) -> Bool { event.getIntegerValueField(.eventSourceUserData) == InputPoster.tag }
}
