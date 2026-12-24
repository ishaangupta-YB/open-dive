import Carbon.HIToolbox
import CoreGraphics
import Foundation
import OpenDiveCore
import Synchronization

/// Watches for the person using the mouse or keyboard. Listen-only, so it can never swallow or delay their
/// input. Four times a second it also checks that it can still see them and that the desktop is still theirs
/// and awake; when not, it asks for a pause, because an agent nobody can interrupt must not go on.
public final class TakeoverMonitor: Sendable {
    private struct State: @unchecked Sendable {
        var detector = TakeoverDetector()
        var port: CFMachPort?, loop: CFRunLoop?
        var surroundings: Surroundings?
        var pointer: CGPoint?
    }
    private let state = Mutex(State())
    private let look: @Sendable () -> Surroundings
    private let onSignal: @Sendable (TakeoverDetector.Signal) -> Void

    /// `onSignal` runs on the event thread and must return at once.
    public convenience init(onSignal: @escaping @Sendable (TakeoverDetector.Signal) -> Void) {
        self.init(look: { .now() }, onSignal: onSignal)
    }

    init(look: @escaping @Sendable () -> Surroundings, onSignal: @escaping @Sendable (TakeoverDetector.Signal) -> Void) {
        self.look = look
        self.onSignal = onSignal
    }

    /// False when macOS refuses. With partial access a tap can slow the whole Mac down, so none is installed then.
    public func start() -> Bool {
        guard look().access == .full else { return false }
        let types: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                    .scrollWheel, .keyDown, .flagsChanged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
                                           callback: { _, type, event, info in
            Unmanaged<TakeoverMonitor>.fromOpaque(info!).takeUnretainedValue().received(type, event)
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        state.withLock { s in
            s.port = port
            s.detector.begin()
        }
        let thread = Thread { [self] in
            guard let port = state.withLock({ s in s.loop = CFRunLoopGetCurrent(); return State(port: s.port) }).port else { return }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent(), 0.25, 0, 0) { [weak self] _ in self?.watch() }
            CFRunLoopTimerSetTolerance(timer, 0.05)
            CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .commonModes)
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    public func stop() {
        let old = state.withLock { s in defer { (s.port, s.loop, s.surroundings) = (nil, nil, nil) }; return State(port: s.port, loop: s.loop) }
        if let port = old.port { CGEvent.tapEnable(tap: port, enable: false); CFMachPortInvalidate(port) }
        if let loop = old.loop { CFRunLoopStop(loop) }
    }

    /// The person started or resumed a task.
    public func begin() { state.withLock { $0.detector.begin() } }

    /// Whether the agent may carry on without being asked after the person took over.
    public func mayResume(after tier: RiskTier, sameApp: Bool) -> Bool {
        state.withLock { $0.detector.mayResume(at: Self.now, after: tier, sameApp: sameApp) } && isWatching
    }

    /// False when input could be missed. No task may run then.
    public var isWatching: Bool { state.withLock { s in s.port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false } && !look().needsPause }

    /// What macOS does when a tap is too slow.
    func disableTap() { state.withLock { s in if let port = s.port { CGEvent.tapEnable(tap: port, enable: false) } } }

    private func received(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { return watch() }
        let input: TakeoverDetector.Input
        switch type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            // Remote desktops and tablets set the position and no delta. At the edge of the screen it is the other way round.
            let old = state.withLock { s in defer { s.pointer = event.location }; return s.pointer } ?? event.location
            let dx = event.getDoubleValueField(.mouseEventDeltaX), dy = event.getDoubleValueField(.mouseEventDeltaY)
            let moved = CGVector(dx: event.location.x - old.x, dy: event.location.y - old.y)
            input = hypot(dx, dy) > hypot(moved.dx, moved.dy) ? .pointerMoved(dx: dx, dy: dy) : .pointerMoved(dx: moved.dx, dy: moved.dy)
        case .scrollWheel: input = .scroll
        case .flagsChanged: input = .modifiers(event.flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl, .maskSecondaryFn, .maskAlphaShift]).rawValue)
        case .keyDown:
            // Holding a key down is one press, not many: a held Escape is not two.
            guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return }
            input = event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape) ? .escape : .key
        default: input = .button
        }
        let isOwn = event.getIntegerValueField(.eventSourceUserData) == InputPoster.tag
        if let signal = state.withLock({ $0.detector.handle(input, at: Self.now, isOwn: isOwn) }) { onSignal(signal) }
    }

    private func watch() {
        let now = look()
        let signal: TakeoverDetector.Signal? = state.withLock { s in
            defer { s.surroundings = now }
            guard let port = s.port else { return nil }
            var isBlind = false
            if !CGEvent.tapIsEnabled(tap: port) {
                CGEvent.tapEnable(tap: port, enable: true)
                isBlind = true // whatever happened meanwhile was missed
            }
            return isBlind || now.isWorse(than: s.surroundings) ? s.detector.interrupted() : nil
        }
        if let signal { onSignal(signal) }
    }

    private static let epoch = ContinuousClock.now
    private static var now: Duration { ContinuousClock.now - epoch }
}
