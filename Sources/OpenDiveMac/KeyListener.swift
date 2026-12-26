import CoreGraphics
import Foundation

/// Hears that keys go down and up in other apps, on the main thread, for the key that is held to speak. It listens only: it can
/// neither swallow nor delay nor change anything, and what is typed is not kept.
public final class KeyListener {
    private let port: CFMachPort, source: CFRunLoopSource, box: Unmanaged<Box>
    private final class Box: @unchecked Sendable { // used on the main thread only
        var port: CFMachPort?
        let hear: @MainActor (CGEventType, CGEvent) -> Void
        init(_ hear: @escaping @MainActor (CGEventType, CGEvent) -> Void) { self.hear = hear }
    }

    /// Nil when macOS does not allow it, which takes the permission for Accessibility.
    @MainActor public init?(_ types: [CGEventType], _ hear: @escaping @MainActor (CGEventType, CGEvent) -> Void) {
        let box = Unmanaged.passRetained(Box(hear)), mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask, callback: { _, type, event, info in
            let box = Unmanaged<Box>.fromOpaque(info!).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let port = box.port { CGEvent.tapEnable(tap: port, enable: true) }
            } else {
                nonisolated(unsafe) let event = event
                MainActor.assumeIsolated { box.hear(type, event) }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: box.toOpaque()), let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { box.release(); return nil }
        box.takeUnretainedValue().port = port
        (self.port, self.source, self.box) = (port, source, box)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    deinit {
        CGEvent.tapEnable(tap: port, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        CFMachPortInvalidate(port)
        // It may be the one that is just calling.
        let box = box
        DispatchQueue.main.async { box.release() }
    }
}
