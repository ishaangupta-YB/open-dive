import Carbon.HIToolbox
import CoreGraphics
import Foundation
import OpenDiveCore

/// A physical key and what has to be held with it.
struct KeyStroke: Sendable {
    var code: CGKeyCode, flags: CGEventFlags

    var modifierKeys: [(CGKeyCode, CGEventFlags)] {
        let all: [(Int, CGEventFlags)] = [(kVK_Command, .maskCommand), (kVK_Shift, .maskShift), (kVK_Option, .maskAlternate), (kVK_Control, .maskControl)]
        return all.filter { flags.contains($0.1) }.map { (CGKeyCode($0.0), $0.1) }
    }
}

/// Finds the key that produces a character on the current layout, so ⌘A is right on AZERTY too.
/// Main actor because macOS ends the process when these functions run anywhere else.
@MainActor enum KeyboardLayout {
    static func stroke(for key: Key, modifiers: Modifiers) -> KeyStroke? {
        let flags = CGEventFlags(modifiers)
        if case .character(let c) = key { return stroke(producing: String(c).lowercased(), holding: flags) }
        return code(for: key).map { KeyStroke(code: $0, flags: flags) }
    }

    private static func code(for key: Key) -> CGKeyCode? {
        let code: Int? = switch key {
        case .enter: kVK_Return
        case .tab: kVK_Tab
        case .space: kVK_Space
        case .delete: kVK_Delete
        case .forwardDelete: kVK_ForwardDelete
        case .escape: kVK_Escape
        case .up: kVK_UpArrow
        case .down: kVK_DownArrow
        case .left: kVK_LeftArrow
        case .right: kVK_RightArrow
        case .home: kVK_Home
        case .end: kVK_End
        case .pageUp: kVK_PageUp
        case .pageDown: kVK_PageDown
        case .function(let n):
            [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13,
             kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20][safe: n - 1]
        case .character: nil
        }
        return code.map { CGKeyCode($0) }
    }

    /// The same key is tried with ⌘ held first: some layouts, such as Dvorak-QWERTY ⌘ and Russian, change under it.
    /// A character that needs Shift or Option, such as "?", brings them along.
    private static func stroke(producing wanted: String, holding flags: CGEventFlags) -> KeyStroke? {
        let command: [CGEventFlags] = flags.contains(.maskCommand) ? [.maskCommand] : []
        // Without Latin letters on the layout, shortcuts use the ASCII one, as macOS does. Plain characters cannot.
        let isShortcut = !flags.intersection([.maskCommand, .maskControl]).isEmpty
        for source in [TISCopyCurrentKeyboardLayoutInputSource(), isShortcut ? TISCopyCurrentASCIICapableKeyboardLayoutInputSource() : nil] {
            guard let source = source?.takeRetainedValue(),
                  let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { continue }
            let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
            for held in command + [[], .maskShift, .maskAlternate, [.maskShift, .maskAlternate]] {
                if let code = code(producing: wanted, holding: held, in: data) { return KeyStroke(code: code, flags: flags.union(held)) }
            }
        }
        return nil
    }

    private static func code(producing wanted: String, holding held: CGEventFlags, in layout: Data) -> CGKeyCode? {
        let state = (held.contains(.maskCommand) ? cmdKey : 0) | (held.contains(.maskShift) ? shiftKey : 0) | (held.contains(.maskAlternate) ? optionKey : 0)
        return layout.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
            // Not the number pad, which has the same characters but other meanings.
            for code in CGKeyCode(0)..<64 {
                var dead: UInt32 = 0, length = 0
                var chars = [UniChar](repeating: 0, count: 4)
                guard UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), UInt32(state >> 8), UInt32(LMGetKbdType()),
                                     OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &length, &chars) == noErr else { continue }
                if String(utf16CodeUnits: chars, count: length).lowercased() == wanted { return code }
            }
            return nil
        }
    }

    /// Shortcuts the system handles itself, such as Spotlight or the app switcher. Only these need the session.
    static func isSystemShortcut(_ stroke: KeyStroke) -> Bool {
        let held = stroke.flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
        if stroke.code == CGKeyCode(kVK_Tab), held.contains(.maskCommand) { return true }
        var raw: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&raw) == noErr, let list = raw?.takeRetainedValue() as? [[String: Any]] else { return false }
        let modifiers = (held.contains(.maskCommand) ? cmdKey : 0) | (held.contains(.maskShift) ? shiftKey : 0)
            | (held.contains(.maskAlternate) ? optionKey : 0) | (held.contains(.maskControl) ? controlKey : 0)
        let mask = cmdKey | shiftKey | optionKey | controlKey
        return list.contains {
            $0["kHISymbolicHotKeyEnabled"] as? Bool == true && $0["kHISymbolicHotKeyCode"] as? Int == Int(stroke.code)
                && ($0["kHISymbolicHotKeyModifiers"] as? Int).map { $0 & mask } == modifiers
        }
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
