import Carbon.HIToolbox
import CoreGraphics
import Foundation
import OpenDiveCore
import Synchronization

/// Watches for the person using the mouse or keyboard. Listen-only, so it can never swallow or delay their input.
public final class TakeoverMonitor: Sendable {
    private let detector = Mutex(TakeoverDetector())
    private let onSignal: @Sendable (TakeoverDetector.Signal) -> Void
    private struct Tap: @unchecked Sendable { var port: CFMachPort?; var loop: CFRunLoop? }
    private let tap = Mutex(Tap())

    /// `onSignal` runs on the event thread and must return at once.
    public init(onSignal: @escaping @Sendable (TakeoverDetector.Signal) -> Void) { self.onSignal = onSignal }

    /// False when macOS refuses. With partial access a tap can slow the whole Mac down, so none is installed then.
    public func start() -> Bool {
        guard Permissions.accessibility == .full else { return false }
        let types: [CGEventType] = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .scrollWheel, .keyDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
                                           callback: { _, type, event, info in
            Unmanaged<TakeoverMonitor>.fromOpaque(info!).takeUnretainedValue().received(type, event)
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap.withLock { $0.port = port }
        let thread = Thread { [self] in
            let port = tap.withLock { t in t.loop = CFRunLoopGetCurrent(); return Tap(port: t.port) }.port!
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    public func stop() {
        let old = tap.withLock { t in defer { t = Tap() }; return t }
        if let port = old.port { CGEvent.tapEnable(tap: port, enable: false); CFMachPortInvalidate(port) }
        if let loop = old.loop { CFRunLoopStop(loop) }
    }

    private func received(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port = tap.withLock({ Tap(port: $0.port) }).port { CGEvent.tapEnable(tap: port, enable: true) }
            return
        }
        let input: TakeoverDetector.Input = switch type {
        case .mouseMoved: .pointerMoved(dx: event.getDoubleValueField(.mouseEventDeltaX), dy: event.getDoubleValueField(.mouseEventDeltaY))
        case .scrollWheel: .scroll
        case .keyDown: event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape) ? .escape : .key
        default: .button
        }
        let isOwn = event.getIntegerValueField(.eventSourceUserData) == InputPoster.tag
        let now = ContinuousClock.now - Self.epoch
        if let signal = detector.withLock({ $0.handle(input, at: now, isOwn: isOwn) }) { onSignal(signal) }
    }

    private static let epoch = ContinuousClock.now
}
