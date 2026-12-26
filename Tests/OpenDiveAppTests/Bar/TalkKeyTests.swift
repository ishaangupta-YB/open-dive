import AppKit
import Carbon.HIToolbox
import OpenDiveCore
import OpenDiveMac
import Testing
@testable import OpenDiveApp

/// S-24: the microphone is open for as long as the key is down, and "it came up" never gets lost.
@MainActor @Suite struct TalkKeyTests {
    @MainActor final class Desk {
        var isDown = false, sent: [SessionCommand] = []
        lazy var key = TalkKey(isDown: { [unowned self] _ in isDown }) { [unowned self] in sent.append($0) }
        init() { _ = key.set(.shortcut(.init(key: .function(17), modifiers: .option))) }
        func press() { isDown = true; key.pressed(); key.look() }
        func hold() async { try? await Task.sleep(for: TalkKey.tap + .milliseconds(30)) }
    }

    @Test func holdingSpeaksAndATapListens() async {
        let desk = Desk()
        desk.press()
        desk.key.pressed() // a key that repeats is one key
        #expect(desk.sent == [.talk] && desk.key.isDown)
        await desk.hold()
        desk.key.released()
        desk.key.released()
        #expect(desk.sent == [.talk, .finishSpeaking] && !desk.key.isDown)
        desk.press()
        desk.key.released()
        #expect(desk.sent.suffix(2) == [.talk, .letGoOfKey])
    }

    /// Another program swallowed the event: the keyboard itself knows better.
    @Test func aLostKeyUpIsSeenAnyway() async {
        let desk = Desk()
        desk.press()
        await desk.hold()
        desk.isDown = false
        for _ in 0..<100 where desk.key.isDown { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(desk.sent == [.talk, .finishSpeaking])
        desk.key.released() // and comes after all
        #expect(desk.sent.count == 2)
    }

    /// Macro pads and remappers press keys no keyboard has. Then the event alone counts, or every sentence would end at once.
    @Test func aKeyTheKeyboardNeverSawWaitsForItsEvent() async {
        let desk = Desk()
        desk.key.pressed()
        for _ in 0..<10 { desk.key.look() }
        await desk.hold()
        #expect(desk.sent == [.talk] && desk.key.isDown)
        desk.key.released()
        #expect(desk.sent == [.talk, .finishSpeaking])
    }

    @Test func whatWasSaidIsForgottenWhenItIsCalledOff() {
        let desk = Desk()
        desk.press()
        desk.key.cancel()
        desk.key.released()
        #expect(desk.sent == [.talk, .use(.typing)] && !desk.key.isDown)
        // Without the yes to voice there is no key, also when it goes while one is held.
        desk.press()
        #expect(desk.key.set(nil))
        #expect(desk.sent.suffix(2) == [.talk, .use(.typing)] && !desk.key.isDown)
    }
}

/// fn, right ⌥ and right ⌘ are no shortcuts: macOS only says that the modifiers changed.
@MainActor @Suite struct ModifierKeyTests {
    @MainActor final class Desk {
        var seen: [String] = []
        lazy var key = ModifierKey(pressed: { [unowned self] in seen.append("down") }, released: { [unowned self] in seen.append("up") }, mixed: { [unowned self] in seen.append("mixed") })
        init(_ kind: ModifierKey.Kind) { key.set(kind) }
        func change(_ code: Int, _ flags: CGEventFlags) { key.changed(Int64(code), flags) }
    }

    @Test func fnDownAndUp() {
        let desk = Desk(.globe)
        desk.change(kVK_Function, .maskSecondaryFn)
        desk.change(kVK_Function, .maskSecondaryFn) // said twice
        desk.change(kVK_Function, [])
        #expect(desk.seen == ["down", "up"])
        // With caps lock on it is still alone.
        desk.change(kVK_Function, [.maskSecondaryFn, .maskAlphaShift])
        desk.change(kVK_Function, .maskAlphaShift)
        #expect(desk.seen.count == 4)
    }

    /// fn⌃← moves a window. Nobody wants to speak then.
    @Test func withAnotherModifierItIsNotForUs() {
        let desk = Desk(.globe)
        desk.change(kVK_Control, .maskControl)
        desk.change(kVK_Function, [.maskControl, .maskSecondaryFn])
        desk.change(kVK_Function, .maskControl)
        #expect(desk.seen.isEmpty)
        desk.change(kVK_Function, .maskSecondaryFn)
        desk.change(kVK_Control, [.maskControl, .maskSecondaryFn])
        desk.change(kVK_Function, .maskControl)
        #expect(desk.seen == ["down", "mixed"])
    }

    @Test func onlyTheRightOneCounts() {
        let desk = Desk(.rightOption), left = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x20), right = CGEventFlags(rawValue: CGEventFlags.maskAlternate.rawValue | 0x40)
        desk.change(kVK_Option, left)
        desk.change(kVK_Option, [])
        #expect(desk.seen.isEmpty)
        desk.change(kVK_RightOption, right)
        desk.change(kVK_RightOption, [])
        #expect(desk.seen == ["down", "up"])
    }

    /// It happened in the finished app: macOS gave out a listener that never heard anything, and the key was dead.
    @Test func aListenerThatHearsNothingIsNoticed() {
        let desk = Desk(.globe)
        desk.key.look(false, [], typed: 7)
        desk.key.look(true, .maskSecondaryFn, typed: 7)
        desk.key.look(true, .maskSecondaryFn, typed: 7)
        #expect(desk.seen == ["down"])
        desk.key.look(false, [], typed: 7)
        #expect(desk.seen == ["down", "up"])
        // After an arrow key from the agent the flag of fn stays set, and nobody holds it.
        for _ in 0..<5 { desk.key.look(false, .maskSecondaryFn, typed: 8) }
        #expect(desk.seen.count == 2)
        // fn and then an arrow: not for us, and not when the arrow is over either, for as long as fn stays down.
        desk.key.look(true, .maskSecondaryFn, typed: 8)
        for _ in 0..<5 { desk.key.look(true, .maskSecondaryFn, typed: 9) }
        #expect(desk.seen.suffix(2) == ["down", "mixed"] && desk.seen.count == 4)
        desk.key.look(false, [], typed: 9)
        desk.key.look(true, .maskSecondaryFn, typed: 9)
        #expect(desk.seen.last == "down" && desk.seen.count == 5)
    }

    /// ⌃ was there first and is let go first: the rest is no press of its own.
    @Test func whatBeganAsAShortcutStaysOne() {
        let desk = Desk(.globe)
        desk.change(kVK_Function, [.maskControl, .maskSecondaryFn])
        desk.change(kVK_Control, .maskSecondaryFn)
        for _ in 0..<3 { desk.key.look(true, .maskSecondaryFn, typed: 1) }
        #expect(desk.seen.isEmpty)
        desk.change(kVK_Function, [])
        desk.change(kVK_Function, .maskSecondaryFn)
        #expect(desk.seen == ["down"])
    }

    @Test func whoElseUsesTheKey() {
        #expect(KeyConflict.text(for: .globe, app: nil, globe: nil) == nil)
        #expect(KeyConflict.text(for: .globe, app: nil, globe: KeyConflict.name(2))?.contains("Do Nothing") == true)
        #expect(KeyConflict.name(0) == nil && KeyConflict.name(nil) == nil)
        #expect(KeyConflict.text(for: .rightOption, app: nil, globe: KeyConflict.name(2)) == nil)
        #expect(KeyConflict.text(for: .rightOption, app: "Wispr Flow", globe: nil)?.contains("Wispr Flow") == true)
        #expect(KeyConflict.text(for: .shortcut, app: "Wispr Flow", globe: nil) == nil)
    }
}

extension Live {
    @Suite struct TalkKeyInEveryApp {
        private func post(_ code: Int, _ isDown: Bool, _ flags: CGEventFlags = .maskAlternate) {
            // A real keyboard marks its function keys, and without the mark macOS does not know the shortcut.
            let flags = code == kVK_F18 ? flags.union(.maskSecondaryFn) : flags
            let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: isDown)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }

        /// The real key over another app: that one keeps its keyboard and gets nothing of it.
        @Test func theKeyWorksOverAnotherAppAndLeavesItAlone() async throws {
            let stage = try await StageApp("idle"), other = try await OtherApp()
            defer { stage.stop(); other.stop() }
            let before = focus()
            // Before the yes the key belongs to everybody.
            post(kVK_F18, true); post(kVK_F18, false)
            try await Task.sleep(for: .milliseconds(200))
            #expect(!stage.commands.contains("talk"))
            stage.tell("talk on")
            try await stage.wait(for: "talk on")
            try await Task.sleep(for: .milliseconds(200))

            post(kVK_F18, true)
            try await stage.waitForCommand("talk")
            try await Task.sleep(for: .milliseconds(500))
            #expect(!stage.commands.contains("finishSpeaking"))
            #expect(try await stage.show("where").bar.isShown, "nobody may be heard without seeing it")
            #expect(focus().app == before.app && focus().element == before.element && keyboardOwner() == other.processID)
            let began = ContinuousClock.now
            post(kVK_F18, false)
            try await stage.waitForCommand("finishSpeaking")
            print("METRIC talk_key_up_ms=\(milliseconds(ContinuousClock.now - began))")

            // A tap.
            var count = stage.commands.count
            post(kVK_F18, true); post(kVK_F18, false)
            try await stage.waitForCommand("letGoOfKey", after: count)
            // Escape while it is down, and it is Escape for nobody else.
            count = stage.commands.count
            post(kVK_F18, true)
            try await stage.waitForCommand("talk", after: count)
            post(kVK_Escape, true); post(kVK_Escape, false)
            try await stage.waitForCommand("use(OpenDiveCore.SessionState.Input.typing)", after: count)
            post(kVK_F18, false)
            // Locked with the key down.
            count = stage.commands.count
            post(kVK_F18, true)
            try await stage.waitForCommand("talk", after: count)
            DistributedNotificationCenter.default().postNotificationName(Notification.Name("com.apple.screenIsLocked"), object: nil, deliverImmediately: true)
            try await stage.waitForCommand("use(OpenDiveCore.SessionState.Input.typing)", after: count)
            post(kVK_F18, false)
            try await Task.sleep(for: .milliseconds(200))
            #expect(!stage.commands.dropFirst(count).contains("finishSpeaking"))
            // The yes taken back.
            count = stage.commands.count
            stage.tell("talk off")
            try await stage.wait(for: "talk off")
            try await Task.sleep(for: .milliseconds(200))
            post(kVK_F18, true); post(kVK_F18, false)
            try await Task.sleep(for: .milliseconds(200))
            #expect(!stage.commands.dropFirst(count).contains("talk"))
        }

        /// The key they get without choosing one.
        @Test func fnWorksOverAnotherApp() async throws {
            let stage = try await StageApp("idle"), other = try await OtherApp()
            defer { stage.stop(); other.stop() }
            func fn(_ isDown: Bool) {
                let e = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Function), keyDown: isDown)
                e?.type = .flagsChanged
                e?.flags = isDown ? .maskSecondaryFn : []
                e?.post(tap: .cghidEventTap)
            }
            let before = focus()
            stage.tell("talk fn")
            try await stage.wait(for: "talk fn")
            try await Task.sleep(for: .milliseconds(300))
            fn(true)
            try await stage.waitForCommand("talk")
            try await Task.sleep(for: .milliseconds(500))
            #expect(focus().app == before.app && focus().element == before.element && keyboardOwner() == other.processID)
            fn(false)
            try await stage.waitForCommand("finishSpeaking")
            var count = stage.commands.count
            fn(true); fn(false)
            try await stage.waitForCommand("letGoOfKey", after: count)
            // fn and an arrow is "page down", and not for us.
            count = stage.commands.count
            fn(true)
            try await stage.waitForCommand("talk", after: count)
            post(kVK_DownArrow, true, [.maskSecondaryFn, .maskNumericPad]); post(kVK_DownArrow, false, [.maskSecondaryFn, .maskNumericPad])
            try await stage.waitForCommand("use(OpenDiveCore.SessionState.Input.typing)", after: count)
            fn(false)
            try await Task.sleep(for: .milliseconds(200))
            #expect(!stage.commands.dropFirst(count).contains("finishSpeaking"))
            // An arrow alone carries the flag of fn as well.
            count = stage.commands.count
            // As the agent sends it: the flag is still there afterwards.
            post(kVK_DownArrow, true, [.maskSecondaryFn, .maskNumericPad]); post(kVK_DownArrow, false, [.maskSecondaryFn, .maskNumericPad])
            try await Task.sleep(for: .milliseconds(700))
            #expect(stage.commands.count == count)
        }
    }
}
