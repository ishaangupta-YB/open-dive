import AppKit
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
            #expect(try await stage.settled("Plain", at: "") == "")
            // Typed text does not depend on the layout, and neither do characters that need Shift.
            #expect(try await desktop.attempt { .type("a?+Я", into: .element(try $0.id("Plain"))) } == nil)
            for c in "?+a" { #expect(try await desktop.attempt { _ in .key(.character(c)) } == nil) }
            #expect(try await stage.settled("Plain", at: "a?+Я?+a") == "a?+Я?+a")
        }
    }

    /// Keys wait in the app's queue, and accessibility does not. The Delete once landed in the field of the next action.
    @Test(arguments: [ControlAccess.scoped, .full]) func theNextActionDoesNotOvertakeKeys(_ access: ControlAccess) async throws {
        let desktop = MacDesktop(access: { access }), stage = try await Stage("fields", in: desktop)
        for _ in 0..<runs(15, full: 60) {
            try await stage.run("clear Plain")
            #expect(try await desktop.attempt { .type("abc", into: .element(try $0.id("Plain"))) } == nil)
            #expect(try await desktop.attempt { _ in .key(.character("a"), modifiers: .command) } == nil)
            #expect(try await desktop.attempt { _ in .key(.delete) } == nil)
            #expect(try await desktop.attempt { .setValue(try $0.id("Slow"), "next") } == nil)
            let plain = try await stage.settled("Plain", at: ""), slow = try await stage.settled("Slow", at: "next")
            #expect(plain == "" && slow == "next", "\(plain) \(slow)")
        }
    }

    @Test func arrowsAndHomeMoveTheCaret() async throws {
        let desktop = MacDesktop(), stage = try await Stage("fields", in: desktop)
        try await stage.run("clear Correcting")
        #expect(try await desktop.attempt { .type("aaaa\naaaa", into: .element(try $0.id("Correcting"))) } == nil)
        for key in [Key.left, .left, .up] { #expect(try await desktop.attempt { _ in .key(key) } == nil) }
        #expect(try await desktop.attempt { _ in .key(.right, modifiers: [.shift, .command]) } == nil)
        #expect(try await desktop.attempt { _ in .key(.forwardDelete) } == nil)
        let text = try await stage.settled("Correcting", at: "aa\naaaa")
        #expect(text == "aa\naaaa")
    }

    @Test func onlyTheSystemsOwnShortcutsGoToTheSession() async throws {
        let desktop = MacDesktop(), tap = try EventRecorder(), stage = try await Stage("controls", in: desktop)
        defer { tap.stop() }
        #expect(try await desktop.attempt { _ in .key(.character("a"), modifiers: .command) } == nil)
        guard case .unsupported? = try await desktop.attempt({ _ in .key(.tab, modifiers: .command) }) else { Issue.record("⌘Tab was sent"); return }
        try await Task.sleep(for: .milliseconds(50))
        #expect(tap.own.isEmpty)
        #expect(try await desktop.attempt { _ in .key(.space, modifiers: .command) } == nil)
        try await Task.sleep(for: .milliseconds(700))
        let front = Perception.front().flatMap { NSRunningApplication(processIdentifier: $0.processID)?.bundleIdentifier }
        print("METRIC after_command_space front=\(front ?? "none") posted=\(tap.own.map { $0.type.rawValue })")
        #expect(tap.own.map { $0.type } == [.keyDown, .keyUp, .flagsChanged])
        #expect(CGEventSource.flagsState(.combinedSessionState).intersection([.maskCommand, .maskShift]).isEmpty)
        Hardware.key(kVK_Escape)
        _ = stage
    }
}
}
