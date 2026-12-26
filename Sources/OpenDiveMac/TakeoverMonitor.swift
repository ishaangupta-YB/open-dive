import Carbon.HIToolbox
import CoreGraphics
import Foundation
import OpenDiveCore
import Synchronization

/// Watches for the person using the mouse or keyboard. Listen-only, so it can never swallow or delay their
/// input. Four times a second it also checks that it can still see them and that the desktop is still theirs
/// and awake; when not, it asks for a pause, because an agent nobody can interrupt must not go on.
///
/// With scoped access there is no tap: it could slow the whole Mac down. The agent then works behind the
/// person's back, so their mouse and keys are no reason to pause, but Escape twice still stops it. That is
/// seen by asking for the state of the key, thirty times a second.
///
/// What it says about our own windows (`OwnWindows`): a click or scroll on them and the Return that sends a text say
/// nothing, and neither does the hand leaving them within a second. Other keys typed there pause, Escape pauses, and
/// Escape twice stops, as everywhere.
public final class TakeoverMonitor: Sendable {
    private struct State: @unchecked Sendable {
        var detector = TakeoverDetector()
        var port: CFMachPort?, loop: CFRunLoop?
        /// What we were allowed when watching began. Nil when not watching.
        var access: ControlAccess?
        var surroundings: Surroundings?
        var isEscapeDown = false, ticks = 0
        var pointer: CGPoint?
    }
    private let state = Mutex(State())
    private let look: @Sendable () -> Surroundings
    private let ours: OwnWindows
    private let onSignal: @Sendable (TakeoverDetector.Signal) -> Void

    /// `onSignal` runs on the event thread and must return at once.
    public convenience init(onSignal: @escaping @Sendable (TakeoverDetector.Signal) -> Void) {
        self.init(look: { .now() }, onSignal: onSignal)
    }

    init(look: @escaping @Sendable () -> Surroundings, ours: OwnWindows = .shared, onSignal: @escaping @Sendable (TakeoverDetector.Signal) -> Void) {
        self.look = look
        self.ours = ours
        self.onSignal = onSignal
    }

    /// False when macOS refuses, or there is no access at all.
    public func start() -> Bool {
        let access = look().access
        guard access != .none else { return false }
        var port: CFMachPort?
        if access == .full {
            port = makeTap()
            guard port != nil else { return false }
        }
        state.withLock { s in
            (s.port, s.access) = (port, access)
            s.detector.begin()
        }
        let thread = Thread { [self] in
            let now = state.withLock { s in s.loop = CFRunLoopGetCurrent(); return State(port: s.port, access: s.access) }
            guard now.access != nil else { return } // stopped before it began
            let port = now.port
            // There is no source any more when `stop` came in between, and adding none ends the app.
            if let port, let source = CFMachPortCreateRunLoopSource(nil, port, 0) { CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes) }
            let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent(), port == nil ? 0.03 : 0.25, 0, 0) { [weak self] _ in self?.tick() }
            CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, .commonModes)
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    private func makeTap() -> CFMachPort? {
        let types: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                    .scrollWheel, .keyDown, .flagsChanged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        return CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
                                           callback: { _, type, event, info in
            Unmanaged<TakeoverMonitor>.fromOpaque(info!).takeUnretainedValue().received(type, event)
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
    }

    public func stop() {
        let old = state.withLock { s in defer { (s.port, s.loop, s.surroundings, s.access) = (nil, nil, nil, nil) }; return State(port: s.port, loop: s.loop) }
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
    public var isWatching: Bool {
        let (began, isBlind) = state.withLock { s in (s.access, s.port.map { !CGEvent.tapIsEnabled(tap: $0) } ?? false) }
        guard let began, !isBlind else { return false }
        let now = look()
        return !now.needsPause && !now.access.isLess(than: began)
    }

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
        let isForUs = switch input {
        case .button, .scroll: !isOwn && ours.contain(event.location)
        case .key: !isOwn && ours.haveKeyboard && [kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.getIntegerValueField(.keyboardEventKeycode)))
        default: false
        }
        if let signal = state.withLock({ $0.detector.handle(input, at: Self.now, isOwn: isOwn, isForUs: isForUs) }) { onSignal(signal) }
    }

    private func tick() {
        let (ticks, hasTap, isRunning) = state.withLock { s in s.ticks += 1; return (s.ticks, s.port != nil, s.access != nil) }
        // A loop forgets a stop that came before it ran.
        guard isRunning else { return CFRunLoopStop(CFRunLoopGetCurrent()) }
        if hasTap || ticks % 8 == 1 { watch() }
        guard !hasTap else { return }
        // Keys we send go straight to an app and never show here.
        let isDown = CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_Escape))
        let signal: TakeoverDetector.Signal? = state.withLock { s in
            defer { s.isEscapeDown = isDown }
            return isDown && !s.isEscapeDown ? s.detector.handle(.escape, at: Self.now, isOwn: false) : nil
        }
        // Once is for whatever app the person is using.
        if signal == .stop { onSignal(.stop) }
    }

    private func watch() {
        let now = look()
        let signal: TakeoverDetector.Signal? = state.withLock { s in
            defer { s.surroundings = now }
            guard s.access != nil else { return nil }
            var isBlind = false
            if let port = s.port, !CGEvent.tapIsEnabled(tap: port) {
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
