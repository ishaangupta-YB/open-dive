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
        init() { _ = key.set(.init(key: .function(17), modifiers: .option)) }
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
    }
}
