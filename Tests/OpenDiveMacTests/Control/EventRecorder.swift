import CoreGraphics
import Foundation
@testable import OpenDiveMac
import Synchronization
import Testing

/// An independent witness: a listen-only tap on the whole session.
final class EventRecorder: Sendable {
    struct Seen: Sendable { var type: CGEventType, posted: UInt64, arrived: UInt64, isOwn: Bool }
    private struct Tap: @unchecked Sendable { var port: CFMachPort?, loop: CFRunLoop? }
    private let seen = Mutex<[Seen]>([])
    private let tap = Mutex(Tap())

    var events: [Seen] { seen.withLock { $0 } }
    var own: [Seen] { events.filter(\.isOwn) }
    func clear() { seen.withLock { $0 = [] } }

    init() throws {
        let types: [CGEventType] = [.mouseMoved, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
                                    .leftMouseDragged, .scrollWheel, .keyDown, .keyUp, .flagsChanged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, info in
            Unmanaged<EventRecorder>.fromOpaque(info!).takeUnretainedValue().add(type, event)
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        let created = Tap(port: try #require(port))
        tap.withLock { $0 = created }
        Thread.detachNewThread { [self] in
            guard let port = tap.withLock({ t in t.loop = CFRunLoopGetCurrent(); return Tap(port: t.port) }).port else { return }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            CFRunLoopRun()
        }
    }

    private func add(_ type: CGEventType, _ event: CGEvent) {
        let isOwn = event.getIntegerValueField(.eventSourceUserData) == InputPoster.tag
        seen.withLock { $0.append(Seen(type: type, posted: event.timestamp, arrived: uptime(), isOwn: isOwn)) }
    }

    /// Must be called: the tap's thread keeps this alive.
    func stop() {
        let old = tap.withLock { t in defer { t = Tap() }; return t }
        if let port = old.port { CFMachPortInvalidate(port) }
        if let loop = old.loop { CFRunLoopStop(loop) }
    }
}

/// Events without our tag, which is all that tells a person's from ours.
enum Hardware {
    static func key(_ code: Int) {
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: down)?.post(tap: .cghidEventTap) }
    }
    static func hold(_ code: Int, milliseconds: Int) async throws {
        CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true)?.post(tap: .cghidEventTap)
        try await Task.sleep(for: .milliseconds(milliseconds))
        CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: false)?.post(tap: .cghidEventTap)
    }
    static func move(to p: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap) }
    static var pointer: CGPoint { CGEvent(source: nil)?.location ?? .zero }
    static var isButtonDown: Bool { CGEventSource.buttonState(.combinedSessionState, button: .left) || CGEventSource.buttonState(.combinedSessionState, button: .right) }
}
