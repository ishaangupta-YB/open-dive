import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Synchronization
import OpenDiveCore

/// The only file allowed to post input events. Every event carries our tag so the takeover monitor
/// can tell it from a person's, and everything pressed is remembered so it can always be released.
final class InputPoster: Sendable {
    static let tag: Int64 = 0x0D17E

    /// `round` goes up on every release. Posting and releasing share this lock, so once `releaseAll` has
    /// raised it, nothing from an earlier round can still get out.
    private struct Held { var keys: Set<CGKeyCode> = []; var button: (CGMouseButton, CGPoint)?; var round = 0 }
    private let held = Mutex(Held())
    @TaskLocal private static var round = 0

    /// Everything posted inside `work` belongs to the round that is open now.
    func inRound<T: Sendable>(isolation: isolated (any Actor)? = #isolation, _ work: () async throws -> T) async throws -> T {
        try await Self.$round.withValue(held.withLock { $0.round }, operation: work)
    }

    /// For effects that are not events, such as an accessibility press.
    func checkRound() throws {
        try Task.checkCancellation()
        guard held.withLock({ $0.round }) == Self.round else { throw CancellationError() }
    }

    func move(to p: CGPoint) throws { try mouse(.mouseMoved, p, .left, [], 0) }

    func click(at p: CGPoint, button: CGMouseButton, count: Int, flags: CGEventFlags) throws {
        let (down, up): (CGEventType, CGEventType) = switch button {
        case .left: (.leftMouseDown, .leftMouseUp)
        case .right: (.rightMouseDown, .rightMouseUp)
        default: (.otherMouseDown, .otherMouseUp)
        }
        try mouse(.mouseMoved, p, button, flags, 0)
        for n in 1...max(1, count) {
            held.withLock { $0.button = (button, p) }
            do { try mouse(down, p, button, flags, n) } catch { held.withLock { $0.button = nil }; throw error }
            // Always paired with its down event, even if we are cancelled in between. A stop may have released it already.
            let stillDown = held.withLock { h in defer { h.button = nil }; return h.button != nil }
            if stillDown { try? mouse(up, p, button, flags, n, evenIfCancelled: true) }
        }
    }

    func drag(from a: CGPoint, to b: CGPoint) async throws {
        try mouse(.mouseMoved, a, .left, [], 0)
        held.withLock { $0.button = (.left, a) }
        defer { releaseButton() }
        try mouse(.leftMouseDown, a, .left, [], 1)
        let steps = 24
        for i in 1...steps {
            let t = Double(i) / Double(steps), p = CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            held.withLock { $0.button = (.left, p) }
            try mouse(.leftMouseDragged, p, .left, [], 1)
            try await Task.sleep(for: .milliseconds(8))
        }
    }

    func scroll(at p: CGPoint, dx: Double, dy: Double) throws {
        try Task.checkCancellation()
        try mouse(.mouseMoved, p, .left, [], 0)
        guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: Int32(clamping: Int(-dy)),
                              wheel2: Int32(clamping: Int(-dx)), wheel3: 0) else { throw DriverError.unsupported("scroll") }
        try post(e)
    }

    /// Independent of the keyboard layout. One event pair per character, checked for cancellation each time.
    ///
    /// Paced, because posted events cannot be taken back: unpaced, 20,000 characters were queued before
    /// the app had shown the first, and all of them still arrived after a stop.
    func type(_ text: String) async throws {
        for (i, ch) in text.enumerated() {
            if i > 0, i % 8 == 0 { try await Task.sleep(for: .milliseconds(8)) }
            try Task.checkCancellation()
            guard !IsSecureEventInputEnabled() else { throw DriverError.secureInputActive }
            if ch.isNewline { try key(CGKeyCode(kVK_Return), flags: []); continue }
            let units = Array(String(ch).utf16)
            for down in [true, false] {
                guard let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down) else { throw DriverError.unsupported("typing") }
                e.flags = []
                e.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                try post(e)
            }
        }
    }

    func key(_ code: CGKeyCode, flags: CGEventFlags) throws {
        try Task.checkCancellation()
        guard !IsSecureEventInputEnabled() else { throw DriverError.secureInputActive }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else { throw DriverError.unsupported("key") }
        down.flags = flags
        up.flags = flags
        held.withLock { _ = $0.keys.insert(code) }
        defer { held.withLock { _ = $0.keys.remove(code) } }
        try post(down)
        try post(up, evenIfCancelled: true)
    }

    func releaseAll() {
        held.withLock { $0.round += 1 }
        releaseButton()
        for code in held.withLock({ h in defer { h.keys = [] }; return h.keys }) {
            if let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) { try? post(e, evenIfCancelled: true) }
        }
    }

    private func releaseButton() {
        guard let (button, p) = held.withLock({ h in defer { h.button = nil }; return h.button }) else { return }
        let up: CGEventType = button == .left ? .leftMouseUp : button == .right ? .rightMouseUp : .otherMouseUp
        try? mouse(up, p, button, [], 1, evenIfCancelled: true)
    }

    private func mouse(_ type: CGEventType, _ p: CGPoint, _ button: CGMouseButton, _ flags: CGEventFlags, _ clicks: Int,
                       evenIfCancelled: Bool = false) throws {
        if !evenIfCancelled { try Task.checkCancellation() }
        guard let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button) else {
            throw DriverError.unsupported("mouse")
        }
        e.flags = flags
        if clicks > 0 { e.setIntegerValueField(.mouseEventClickState, value: Int64(clicks)) }
        try post(e, evenIfCancelled: evenIfCancelled)
    }

    private func post(_ e: CGEvent, evenIfCancelled: Bool = false) throws {
        e.setIntegerValueField(.eventSourceUserData, value: Self.tag)
        let round = Self.round
        try held.withLock { h in
            guard evenIfCancelled || h.round == round else { throw CancellationError() }
            e.post(tap: .cghidEventTap)
        }
    }
}

/// Finds the key that produces a character on the current layout, so ⌘A is right on AZERTY too.
@MainActor enum KeyboardLayout {
    static func code(for key: Key) -> CGKeyCode? {
        switch key {
        case .enter: CGKeyCode(kVK_Return)
        case .tab: CGKeyCode(kVK_Tab)
        case .space: CGKeyCode(kVK_Space)
        case .delete: CGKeyCode(kVK_Delete)
        case .forwardDelete: CGKeyCode(kVK_ForwardDelete)
        case .escape: CGKeyCode(kVK_Escape)
        case .up: CGKeyCode(kVK_UpArrow)
        case .down: CGKeyCode(kVK_DownArrow)
        case .left: CGKeyCode(kVK_LeftArrow)
        case .right: CGKeyCode(kVK_RightArrow)
        case .home: CGKeyCode(kVK_Home)
        case .end: CGKeyCode(kVK_End)
        case .pageUp: CGKeyCode(kVK_PageUp)
        case .pageDown: CGKeyCode(kVK_PageDown)
        case .function(let n):
            [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13,
             kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20][safe: n - 1].map { CGKeyCode($0) }
        case .character(let c): code(producing: String(c).lowercased())
        }
    }

    private static func code(producing wanted: String) -> CGKeyCode? {
        // Non-Latin layouts (Cyrillic, Greek) have no Latin letters; shortcuts there use the ASCII layout.
        for source in [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()] {
            guard let source = source?.takeRetainedValue(),
                  let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { continue }
            let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
            let hit: CGKeyCode? = data.withUnsafeBytes { bytes in
                guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
                for code in CGKeyCode(0)..<128 {
                    var dead: UInt32 = 0, length = 0
                    var chars = [UniChar](repeating: 0, count: 4)
                    guard UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                                         OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &chars) == noErr else { continue }
                    if String(utf16CodeUnits: chars, count: length).lowercased() == wanted { return code }
                }
                return nil
            }
            if let hit { return hit }
        }
        return nil
    }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

extension CGEventFlags {
    init(_ m: Modifiers) {
        self = []
        if m.contains(.command) { insert(.maskCommand) }
        if m.contains(.shift) { insert(.maskShift) }
        if m.contains(.option) { insert(.maskAlternate) }
        if m.contains(.control) { insert(.maskControl) }
    }
}
