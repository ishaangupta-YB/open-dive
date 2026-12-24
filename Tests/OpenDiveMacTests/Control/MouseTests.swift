import AppKit
import OpenDiveCore
import OpenDiveMac
import Testing

extension Live { @Suite struct MouseTests {
    @Test func everyKindOfClickArrives() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        for (button, code) in [(MouseButton.left, "0"), (.right, "1"), (.middle, "2")] {
            for count in 1...3 {
                try await stage.run("reset")
                let mark = stage.mark
                #expect(try await desktop.attempt { .click(.element(try $0.id("Pad")), button: button, count: count) } == nil)
                let expected = (1...count).flatMap { [["down", code, "\($0)"], ["up", code, "\($0)"]] }
                for _ in 0..<50 where stage.records("pad", since: mark).count < expected.count { try await Task.sleep(for: .milliseconds(5)) }
                #expect(stage.records("pad", since: mark).map { Array($0.words.prefix(3)) } == expected)
            }
        }
        // Exactly in the middle, and with the modifiers both in the event and for apps that ask the system.
        let mark = stage.mark
        #expect(try await desktop.attempt { .click(.element(try $0.id("Pad")), modifiers: [.command, .shift]) } == nil)
        try await stage.wait(for: "the click", since: mark) { $0.kind == "pad" && $0.words[0] == "up" }
        #expect(CGEventSource.flagsState(.combinedSessionState).intersection([.maskCommand, .maskShift]).isEmpty, "the person's next click would be a ⌘-click")
        let flags = "\(NSEvent.ModifierFlags([.command, .shift]).rawValue)"
        #expect(stage.records("pad", since: mark).first?.words.suffix(2) == ["100", "60"])
        #expect(stage.records("event", since: mark).filter { $0.words[1] == "down" }.map { [$0.words[4], $0.words[6]] } == [[flags, flags]])
    }

    @Test func hoverDragAndSlider() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        try await stage.run("reset")
        #expect(try await desktop.attempt { .hover(.element(try $0.id("Volume"))) } == nil)
        let mark = stage.mark
        #expect(try await desktop.attempt { .hover(.element(try $0.id("Pad"))) } == nil)
        try await stage.wait(for: "the pointer arriving", since: mark) { $0.kind == "hover" }
        #expect(try await desktop.attempt { .drag(from: .element(try $0.id("Parcel")), to: .element(try $0.id("Shelf"))) } == nil)
        try await stage.wait(for: "the drop", since: mark) { $0.kind == "dropped" }
        #expect(stage.records("dropped", since: mark).map { $0.words } == [["Shelf"]])
        #expect(try await desktop.attempt { s in
            let p = try s.center("Volume")
            return .drag(from: .point(Point(x: p.x - 90, y: p.y)), to: .point(Point(x: p.x + 50, y: p.y)))
        } == nil)
        try await stage.run("volume")
        let volume = Int(stage.records("volume").last?.words[0] ?? "") ?? 0
        #expect((65...85).contains(volume), "\(volume)")
    }

    /// The setting turns the wheel of a real mouse around and must not turn ours.
    @Test func scrollingIsExactInBothDirections() async throws {
        func shell(_ path: String, _ arguments: String...) throws {
            let p = try Process.run(URL(filePath: path), arguments: arguments)
            while p.isRunning { usleep(5_000) }
        }
        func setNatural(_ on: Bool) throws {
            try shell("/usr/bin/defaults", "write", "-g", "com.apple.swipescrolldirection", "-bool", "\(on)")
            try shell("/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings", "-u")
        }
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        defer { try? setNatural(true) }
        for natural in [false, true] {
            try setNatural(natural)
            try await stage.run("reset")
            for (dx, dy, x, y) in [(0.0, 730.0, "0", "730"), (250, 0, "250", "730"), (-50, -430, "200", "300")] {
                let mark = stage.mark
                #expect(try await desktop.attempt { .scroll(.element(try $0.id("Page")), dx: dx, dy: dy) } == nil)
                _ = try? await stage.wait(for: "the page moving", since: mark, seconds: 1) { $0.kind == "scrolled" && $0.words == [x, y] }
                #expect(stage.records("scrolled", since: mark).last?.words == [x, y], "natural scrolling \(natural)")
            }
        }
    }

    @Test func menusAndDialogsAreOpenedOnce() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        #expect(try await desktop.attempt { .click(.element(try $0.id("Colour"))) } == nil)
        let menu = try await desktop.sees("Green")
        try await desktop.perform(.click(.element(menu.id("Green"))), in: menu)
        try await stage.wait(for: "the choice") { $0.kind == "picked" }
        #expect(stage.records("picked").map { $0.words } == [["Green"]])

        #expect(try await desktop.attempt { .click(.element(try $0.id("Ask"))) } == nil)
        let dialog = try await desktop.sees("OK")
        try await desktop.perform(.click(.element(dialog.id("OK"))), in: dialog)
        try await stage.wait(for: "the answer") { $0.kind == "answered" }
        try await Task.sleep(for: .milliseconds(300))
        #expect(stage.records("pressed").map { $0.words } == [["Ask"]])
    }

    @Test func aPressLeavesThePointerAlone() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop), tap = try EventRecorder()
        defer { tap.stop() }
        Hardware.move(to: CGPoint(x: 5, y: 400))
        try await Task.sleep(for: .milliseconds(50))
        #expect(try await desktop.attempt { .click(.element(try $0.id("Target"))) } == nil)
        try await stage.wait(for: "the press") { $0.kind == "pressed" }
        #expect(Hardware.pointer == CGPoint(x: 5, y: 400))
        #expect(tap.own.isEmpty)
    }
}
}
