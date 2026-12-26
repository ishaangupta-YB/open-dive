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
        var isDownNow: Bool {
            self == .globe ? CGEventSource.flagsState(.hidSystemState).contains(.maskSecondaryFn) : CGEventSource.keyState(.hidSystemState, key: CGKeyCode(code))
        }
    }

    private let pressed: () -> Void, released: () -> Void, mixed: () -> Void
    private(set) var kind: Kind?
    private var isDown = false, flags: Tap?, keys: Tap?, poll: Timer?, waiting: Task<Void, Never>?, typed: UInt32 = 0

    /// `mixed`: another key came while it was down, so it was never meant for us.
    init(pressed: @escaping () -> Void, released: @escaping () -> Void, mixed: @escaping () -> Void) { (self.pressed, self.released, self.mixed) = (pressed, released, mixed) }

    func set(_ kind: Kind?) {
        guard kind != self.kind else { return }
        (flags, keys, isDown) = (nil, nil, false)
        poll?.invalidate()
        waiting?.cancel()
        (self.kind, poll, waiting) = (kind, nil, nil)
        guard kind != nil else { return }
        watch()
        // Without Accessibility macOS shows us no keys, and that can come at any time.
        waiting = Task { [weak self] in for await _ in Permissions.controlChanges() { self?.watch() } }
    }

    private func watch() {
        guard let kind, flags == nil else { return }
        flags = Tap([.flagsChanged]) { [weak self] _, event in self?.changed(event.getIntegerValueField(.keyboardEventKeycode), event.flags) }
        if flags != nil {
            poll?.invalidate()
            poll = nil
        } else if poll == nil {
            // The state of a key may be asked for without a permission. Thirty times a second is as fast as a finger.
            let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.ask(kind) } }
            timer.tolerance = 0.01
            RunLoop.main.add(timer, forMode: .common)
            poll = timer
        }
    }

    private func ask(_ kind: Kind) {
        let all = CGEventSource.flagsState(.combinedSessionState), count = CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
        if isDown, count != typed { return mix() }
        // An arrow key sets the flag of fn as well, and was typed.
        let now = all.rawValue & kind.side != 0
        if now != isDown, !now || count == typed { changed(Int64(kind.code), all) }
        typed = count
    }

    func changed(_ code: Int64, _ now: CGEventFlags) {
        guard let kind else { return }
        guard let goesDown = kind.isDown(code, now) else { if isDown, !kind.isAlone(now) { mix() }; return }
        guard goesDown != isDown else { return }
        if goesDown {
            guard kind.isAlone(now) else { return }
            isDown = true
            // Only now does anybody look at what is typed, and only at whether something is.
            let clicks: [CGEventType] = kind == .globe ? [] : [.leftMouseDown, .rightMouseDown]
            keys = Tap([.keyDown] + clicks) { [weak self] type, event in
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
        (isDown, keys) = (false, nil)
        mixed()
    }

    /// Listens on the main thread and never delays anybody. Nil when macOS does not allow it.
    private final class Tap {
        private let port: CFMachPort, source: CFRunLoopSource, box: Unmanaged<Box>
        private final class Box: @unchecked Sendable { // used on the main thread only
            var port: CFMachPort?
            let hear: @MainActor (CGEventType, CGEvent) -> Void
            init(_ hear: @escaping @MainActor (CGEventType, CGEvent) -> Void) { self.hear = hear }
        }

        init?(_ types: [CGEventType], _ hear: @escaping @MainActor (CGEventType, CGEvent) -> Void) {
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
    static func openKeyboard() { if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") { NSWorkspace.shared.open(url) } }
}

extension Preferences.TalkKey {
    /// In a sentence: "hold fn".
    var name: String { switch self { case .globe: "fn"; case .rightOption: "right ⌥"; case .rightCommand: "right ⌘"; case .shortcut: "the shortcut" } }
}
extension Preferences {
    @MainActor var talkKeyName: String { talkKey == .shortcut ? ShortcutCheck.text(talkShortcut) : talkKey.name }
}
