import Carbon.HIToolbox
import OpenDiveCore
@testable import OpenDiveMac
import Testing

extension Live { @Suite struct KeyTests {
    /// Runs `work` with another keyboard layout, then goes back. Input source calls belong on the main actor.
    @MainActor static func with(layout name: String, _ work: () async throws -> Void) async throws {
        let before = TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue()
        let all = TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
        let wanted = try #require(all.first { source in
            TISGetInputSourceProperty(source, kTISPropertyInputSourceID).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String } == "com.apple.keylayout.\(name)"
        })
        defer { TISSelectInputSource(before) }
        TISEnableInputSource(wanted)
        #expect(TISSelectInputSource(wanted) == noErr)
        try await Task.sleep(for: .milliseconds(200)) // other apps are told a little later
        try await work()
    }

    @Test(arguments: ["US", "French", "Dvorak", "DVORAK-QWERTYCMD", "Russian"]) @MainActor
    func shortcutsAreRightOnEveryLayout(_ layout: String) async throws {
        let desktop = MacDesktop(), stage = try await Stage("fields", in: desktop)
        try await Self.with(layout: layout) {
            try await stage.run("clear Plain")
            #expect(try await desktop.attempt { .type("replace me", into: .element(try $0.id("Plain"))) } == nil)
            #expect(try await desktop.attempt { _ in .key(.character("a"), modifiers: .command) } == nil)
            #expect(try await desktop.attempt { _ in .key(.delete) } == nil)
            try await stage.run("done")
            #expect(try await stage.value("Plain").shown == "")
            // Typed text does not depend on the layout, and neither do characters that need Shift.
            #expect(try await desktop.attempt { .type("a?+Я", into: .element(try $0.id("Plain"))) } == nil)
            for c in "?+a" { #expect(try await desktop.attempt { _ in .key(.character(c)) } == nil) }
            try await stage.run("done")
            #expect(try await stage.value("Plain").shown == "a?+Я?+a")
        }
    }

    @Test func arrowsAndHomeMoveTheCaret() async throws {
        let desktop = MacDesktop(), stage = try await Stage("fields", in: desktop)
        try await stage.run("clear Correcting")
        #expect(try await desktop.attempt { .type("abcd\nefgh", into: .element(try $0.id("Correcting"))) } == nil)
        for key in [Key.left, .left, .up] { #expect(try await desktop.attempt { _ in .key(key) } == nil) }
        #expect(try await desktop.attempt { _ in .key(.right, modifiers: [.shift, .command]) } == nil)
        #expect(try await desktop.attempt { _ in .key(.forwardDelete) } == nil)
        try await stage.run("done")
        #expect(try await stage.value("Correcting").shown == "ab\nefgh")
    }

    /// ⌘Tab only reaches the system through the session, and leaves no modifier behind.
    @Test func systemShortcutsGoToTheSystem() async throws {
        let desktop = MacDesktop(), tap = try EventRecorder()
        defer { tap.stop() }
        let other = try await Stage("other", in: desktop), stage = try await Stage("controls", in: desktop)
        #expect(try await desktop.attempt { _ in .key(.tab, modifiers: .command) } == nil)
        for _ in 0..<100 where Perception.front()?.processID == stage.app.processID { try await Task.sleep(for: .milliseconds(20)) }
        #expect(Perception.front()?.processID == other.app.processID)
        #expect(tap.own.map { $0.type.rawValue } == [12, 10, 11, 12]) // ⌘ down, Tab down, Tab up, ⌘ up
        #expect(!CGEventSource.flagsState(.combinedSessionState).contains(.maskCommand))
        // An ordinary shortcut goes to the app alone.
        tap.clear()
        #expect(try await desktop.attempt { _ in .key(.character("a"), modifiers: .command) } == nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(tap.own.isEmpty)
    }
}
}
