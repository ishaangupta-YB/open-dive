import AppKit
import Carbon.HIToolbox
import OpenDiveCore
import OpenDiveMac

/// Reads, writes and checks shortcuts. Settings uses it to record one.
@MainActor enum ShortcutCheck {
    enum Problem: Hashable {
        /// It would take a key away from everything the person types.
        case needsModifier
        /// macOS does something with it itself.
        case system
        /// Another app has it.
        case taken
        /// The keyboard has no such key.
        case unknownKey

        var text: String {
            switch self {
            case .needsModifier: "Add ⌃, ⌥ or ⌘, or the key would no longer type."
            case .system: "macOS uses this shortcut itself."
            case .taken: "Another app uses this shortcut."
            case .unknownKey: "This keyboard has no such key."
            }
        }
    }

    /// Nil when the shortcut is free. `current` is the one in use now, which is taken only by ourselves.
    static func problem(with shortcut: Preferences.Shortcut, current: Preferences.Shortcut? = nil) -> Problem? {
        if case .function = shortcut.key {} else if shortcut.modifiers.isSubset(of: .shift) { return .needsModifier }
        guard let stroke = KeyboardLayout.stroke(for: shortcut.key, modifiers: shortcut.modifiers) else { return .unknownKey }
        if KeyboardLayout.isSystemShortcut(stroke), !(switchesKeyboards(shortcut) && keyboards < 2) { return .system }
        guard shortcut != current else { return nil }
        var id: EventHotKeyRef?
        guard GlobalShortcut.register(stroke, options: OptionBits(kEventHotKeyExclusive), into: &id) else { return .taken }
        UnregisterEventHotKey(id)
        return nil
    }

    /// The first of a few good ones that is free.
    static var suggestion: Preferences.Shortcut? {
        [[Modifiers.option], [.control, .shift], [.command, .shift], [.option, .shift]].map { Preferences.Shortcut(key: .space, modifiers: Modifiers($0)) }.first { problem(with: $0) == nil }
    }

    /// What the person pressed. Nil for a key that has no name here, or a modifier alone.
    static func read(_ event: NSEvent) -> Preferences.Shortcut? {
        guard event.type == .keyDown else { return nil }
        let modifiers = Modifiers(event.modifierFlags)
        let named: [Key] = [.space, .enter, .tab, .delete, .forwardDelete, .escape, .up, .down, .left, .right, .home, .end, .pageUp, .pageDown] + (1...20).map(Key.function)
        if let key = named.first(where: { KeyboardLayout.stroke(for: $0, modifiers: [])?.code == event.keyCode }) { return .init(key: key, modifiers: modifiers) }
        guard let c = event.charactersIgnoringModifiers?.lowercased().first, !c.isWhitespace else { return nil }
        return .init(key: .character(c), modifiers: modifiers)
    }

    /// As menus write it: "⌃Space".
    static func text(_ shortcut: Preferences.Shortcut) -> String {
        let key = switch shortcut.key {
        case .character(let c): c.uppercased()
        case .space: "Space"
        case .enter: "↩"
        case .tab: "⇥"
        case .delete: "⌫"
        case .forwardDelete: "⌦"
        case .escape: "⎋"
        case .up: "↑"
        case .down: "↓"
        case .left: "←"
        case .right: "→"
        case .home: "↖"
        case .end: "↘"
        case .pageUp: "⇞"
        case .pageDown: "⇟"
        case .function(let n): "F\(n)"
        }
        return text(shortcut.modifiers) + key
    }

    static func text(_ m: Modifiers) -> String { (m.contains(.control) ? "⌃" : "") + (m.contains(.option) ? "⌥" : "") + (m.contains(.shift) ? "⇧" : "") + (m.contains(.command) ? "⌘" : "") }

    /// ⌃Space and ⌃⌥Space go to the next keyboard. With only one they do nothing, although macOS lists them as in use.
    private static func switchesKeyboards(_ s: Preferences.Shortcut) -> Bool { s.key == .space && [.control, [.control, .option]].contains(s.modifiers) }

    private static var keyboards: Int {
        let wanted = [kTISPropertyInputSourceIsSelectCapable!: true, kTISPropertyInputSourceCategory!: kTISCategoryKeyboardInputSource!] as [CFString: Any]
        return CFArrayGetCount(TISCreateInputSourceList(wanted as CFDictionary, false)?.takeRetainedValue() ?? [] as CFArray)
    }
}

/// One shortcut that works in every app. Needs no permission.
@MainActor final class GlobalShortcut {
    private static var action: (@MainActor () -> Void)?
    private static var isListening = false
    private var id: EventHotKeyRef?

    init(_ action: @escaping @MainActor () -> Void) { Self.action = action }

    /// False when macOS will not have it.
    func set(_ shortcut: Preferences.Shortcut) -> Bool {
        if let id { UnregisterEventHotKey(id) }
        id = nil
        Self.listen()
        guard let stroke = KeyboardLayout.stroke(for: shortcut.key, modifiers: shortcut.modifiers) else { return false }
        return Self.register(stroke, options: 0, into: &id)
    }

    fileprivate static func register(_ stroke: KeyStroke, options: OptionBits, into id: inout EventHotKeyRef?) -> Bool {
        let modifiers = (stroke.flags.contains(.maskCommand) ? cmdKey : 0) | (stroke.flags.contains(.maskShift) ? shiftKey : 0)
            | (stroke.flags.contains(.maskAlternate) ? optionKey : 0) | (stroke.flags.contains(.maskControl) ? controlKey : 0)
        return RegisterEventHotKey(UInt32(stroke.code), UInt32(modifiers), EventHotKeyID(signature: 0x4F444956, id: 1), GetApplicationEventTarget(), options, &id) == noErr
    }

    private static func listen() {
        guard !isListening else { return }
        isListening = true
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // macOS calls this on the main thread.
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in MainActor.assumeIsolated { GlobalShortcut.action?() }; return noErr }, 1, &pressed, nil, nil)
    }
}

extension Modifiers {
    init(_ flags: NSEvent.ModifierFlags) {
        self = []
        if flags.contains(.command) { insert(.command) }
        if flags.contains(.shift) { insert(.shift) }
        if flags.contains(.option) { insert(.option) }
        if flags.contains(.control) { insert(.control) }
    }
}
