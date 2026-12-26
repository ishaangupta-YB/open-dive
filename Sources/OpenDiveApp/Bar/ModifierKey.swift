import AppKit
import Carbon.HIToolbox
import OpenDiveCore
import OpenDiveMac

/// fn, right ⌥ or right ⌘, pressed alone. macOS has no shortcut for a modifier, so its state is watched. Nothing is taken from anybody:
/// the key still does whatever it does elsewhere.
@MainActor final class ModifierKey {
    struct Kind: Hashable {
        let code: Int, flag: CGEventFlags
        /// Left and right carry the same flag. This bit is only set for ours.
        let side: UInt64
        static func == (a: Self, b: Self) -> Bool { a.code == b.code }
        func hash(into h: inout Hasher) { h.combine(code) }
        static let globe = Kind(code: kVK_Function, flag: .maskSecondaryFn, side: CGEventFlags.maskSecondaryFn.rawValue)
        static let rightOption = Kind(code: kVK_RightOption, flag: .maskAlternate, side: 0x40)
        static let rightCommand = Kind(code: kVK_RightCommand, flag: .maskCommand, side: 0x10)

        /// Nil when the event is about another key. Arrows and function keys carry the flag of fn too, but are no change of modifiers.
        func isDown(_ code: Int64, _ flags: CGEventFlags) -> Bool? { code == Int64(self.code) ? flags.rawValue & side != 0 : nil }
        /// With another modifier it is part of somebody's shortcut.
        func isAlone(_ flags: CGEventFlags) -> Bool { flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl]).subtracting(flag).isEmpty }
        /// The key and not its flag: after an arrow key that a program sent, the flag of fn stays set although nobody holds anything.
        var isDownNow: Bool { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(code)) }
    }

    private let pressed: () -> Void, released: () -> Void, mixed: () -> Void
    private(set) var kind: Kind?
    private var isDown = false, flags: KeyListener?, keys: KeyListener?, poll: Timer?, waiting: Task<Void, Never>?, typed: UInt32?
    /// Whether the last change came from the listener.
    private var hears = false
    /// It is still down, but was part of something else. It has to come up before it can mean us again.
    private var isSpent = false

    /// `mixed`: another key came while it was down, so it was never meant for us.
    init(pressed: @escaping () -> Void, released: @escaping () -> Void, mixed: @escaping () -> Void) { (self.pressed, self.released, self.mixed) = (pressed, released, mixed) }

    func set(_ kind: Kind?) {
        guard kind != self.kind else { return }
        (flags, keys, isDown, isSpent) = (nil, nil, false, false)
        poll?.invalidate()
        waiting?.cancel()
        (self.kind, poll, waiting) = (kind, nil, nil)
        guard kind != nil else { return }
        watch()
        // Without Accessibility macOS shows us no keys, and that can come at any time.
        waiting = Task { [weak self] in for await _ in Permissions.controlChanges() { self?.watch() } }
    }

    /// Listening is best. But macOS may hand out a listener that never hears anything, depending on which permissions were given and
    /// taken in which order. So the state of the key is asked for as well: now and then, and as fast as a finger once that has been
    /// the first to know. Asking takes no permission.
    private func watch() {
        guard kind != nil else { return }
        if flags == nil { flags = KeyListener([.flagsChanged]) { [weak self] _, event in self?.heard(event) } }
        // Whatever it was, it may hear now.
        ask(every: flags == nil ? Self.quick : Self.slow)
    }
    private static let quick = 0.03, slow = 0.2

    private func ask(every pause: Double) {
        guard poll?.timeInterval != pause else { return }
        poll?.invalidate()
        let timer = Timer(timeInterval: pause, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.look(self?.kind?.isDownNow ?? false, CGEventSource.flagsState(.combinedSessionState), typed: CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)) }
        }
        timer.tolerance = pause / 3
        RunLoop.main.add(timer, forMode: .common)
        poll = timer
    }

    private func heard(_ event: CGEvent) {
        hears = true
        changed(event.getIntegerValueField(.keyboardEventKeycode), event.flags)
    }

    /// Whether the key is down, the modifiers, and how many keys were ever typed.
    func look(_ now: Bool, _ all: CGEventFlags, typed count: UInt32) {
        guard let kind else { return }
        let hasTyped = typed.map { $0 != count } ?? false
        typed = count
        if isDown, now, hasTyped, !hears { return mix() }
        if !now { isSpent = false }
        guard now != isDown, !isSpent else { return }
        // The listener has not said so. It is deaf, or an event was lost, and then this is the way.
        hears = false
        ask(every: Self.quick)
        changed(Int64(kind.code), now ? all.union(CGEventFlags(rawValue: kind.side)) : all.subtracting(CGEventFlags(rawValue: kind.side)))
    }

    func changed(_ code: Int64, _ now: CGEventFlags) {
        guard let kind else { return }
        guard let goesDown = kind.isDown(code, now) else { if isDown, !kind.isAlone(now) { mix() }; return }
        if !goesDown { isSpent = false }
        guard goesDown != isDown, !isSpent else { return }
        if goesDown {
            guard kind.isAlone(now) else { return isSpent = true }
            isDown = true
            // Only now does anybody look at what is typed, and only at whether something is.
            let clicks: [CGEventType] = kind == .globe ? [] : [.leftMouseDown, .rightMouseDown]
            keys = KeyListener([.keyDown] + clicks) { [weak self] type, event in
                // What the agent does meanwhile is not the person. macOS itself reports a key 179 for the globe.
                if !PersonInput.isOurs(event), type != .keyDown || event.getIntegerValueField(.keyboardEventKeycode) != 179 { self?.mix() }
            }
            pressed()
        } else {
            (isDown, keys) = (false, nil)
            released()
        }
    }

    private func mix() {
        guard isDown else { return }
        (isDown, isSpent, keys) = (false, true, nil)
        mixed()
    }
}

/// Who else does something when the key for speaking is pressed.
@MainActor enum KeyConflict {
    /// What macOS does with 🌐: System Settings, Keyboard. Nil when nothing, or when nobody ever chose.
    static var globe: String? { name(chosen) }
    /// They have set it to "Do Nothing".
    static var isGlobeFree: Bool { chosen == 0 }
    private static var chosen: Int? { CFPreferencesCopyAppValue("AppleFnUsageType" as CFString, "com.apple.HIToolbox" as CFString) as? Int }
    static func name(_ use: Int?) -> String? { switch use { case 1: "changes the keyboard"; case 2: "shows emoji"; case 3: "starts Dictation"; default: nil } }

    /// Apps that listen to a held key as well. They are told apart by name, since some change their bundle ID.
    private static let dictation = ["wispr flow", "superwhisper", "aqua voice", "voiceink", "willow", "typeless", "macwhisper"]
    static var app: String? { NSWorkspace.shared.runningApplications.lazy.compactMap(\.localizedName).first { name in dictation.contains { name.lowercased().hasPrefix($0) } } }

    static func text(for key: Preferences.TalkKey, app: String? = app, globe: String? = globe) -> String? {
        guard key != .shortcut else { return nil }
        if let app { return "\(app) is running and may listen to \(key.name) as well. Then both hear you. Choose another key in one of them." }
        if key == .globe, let globe { return "macOS also \(globe) when you tap 🌐. In System Settings, Keyboard, set “Press 🌐 key to” to “Do Nothing”." }
        return nil
    }
}

extension Preferences.TalkKey {
    /// In a sentence: "hold fn".
    var name: String { switch self { case .globe: "fn"; case .rightOption: "right ⌥"; case .rightCommand: "right ⌘"; case .shortcut: "the shortcut" } }
}
extension Preferences {
    @MainActor var talkKeyName: String { talkKey == .shortcut ? ShortcutCheck.text(talkShortcut) : talkKey.name }
}
