import Foundation
import OpenDiveCore

/// Reads the many ways models write keys: `Return`, `ctrl+s`, `CMD`, `Page_Down`, `ArrowUp`.
enum KeyCombo {
    private static let held: [String: Modifiers] = [
        "cmd": .command, "command": .command, "meta": .command, "super": .command, "win": .command, "⌘": .command,
        "ctrl": .control, "control": .control, "⌃": .control,
        "alt": .option, "option": .option, "opt": .option, "⌥": .option, "shift": .shift, "⇧": .shift,
    ]

    /// Names that `Key(name:)` does not know. Without underscores, dashes and spaces.
    private static let keys: [String: Key] = [
        "return": .enter, "kpenter": .enter, "esc": .escape, "backspace": .delete,
        // Every provider writes the Mac's delete key as backspace, so "delete" is the other one.
        "delete": .forwardDelete, "del": .forwardDelete, "forwarddelete": .forwardDelete,
        "arrowup": .up, "arrowdown": .down, "arrowleft": .left, "arrowright": .right,
        "pageup": .pageUp, "pagedown": .pageDown, "pgup": .pageUp, "pgdn": .pageDown, "prior": .pageUp, "next": .pageDown,
        "spacebar": .space, "plus": .character("+"), "minus": .character("-"), "equal": .character("="),
        "comma": .character(","), "period": .character("."), "slash": .character("/"), "backslash": .character("\\"),
        "semicolon": .character(";"), "apostrophe": .character("'"), "grave": .character("`"),
        "bracketleft": .character("["), "bracketright": .character("]"),
    ]

    static func parse(_ combo: String) -> (Key, Modifiers)? {
        parse(parts: combo.split(separator: "+", omittingEmptySubsequences: true).map(String.init) + (combo.hasSuffix("+") ? ["plus"] : []))
    }

    static func parse(parts: [String]) -> (Key, Modifiers)? {
        guard let last = parts.last, let mods = modifiers(parts.dropLast()) else { return nil }
        if last == " " { return (.space, mods) }
        let name = last.trimmingCharacters(in: .whitespaces).lowercased()
        let plain = name.count == 1 ? name : name.filter { !"_- ".contains($0) }
        guard let key = keys[plain] ?? Key(name: plain) else { return nil }
        return (key, mods)
    }

    static func modifiers(_ combo: String) -> Modifiers? { modifiers(combo.split(separator: "+").map(String.init)) }

    static func modifiers(_ names: some Sequence<String>) -> Modifiers? {
        var all: Modifiers = []
        for name in names {
            guard let one = held[name.trimmingCharacters(in: .whitespaces).lowercased()] else { return nil }
            all.insert(one)
        }
        return all
    }
}
