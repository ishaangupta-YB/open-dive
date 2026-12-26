import AppKit
import OpenDiveCore
import OpenDiveMac
import Testing

extension Live { @Suite struct MenuTests {
    @Test func aPopUpTakesTheNameOfAnEntry() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        for name in ["Green", "Blue", "Red"] {
            let mark = stage.mark
            #expect(try await desktop.attempt { .setValue(try $0.id("Colour"), name) } == nil)
            try await stage.wait(for: "the choice", since: mark) { $0.kind == "picked" && $0.words.first == name }
            #expect(try await desktop.sees("Colour").labelled("Colour").value == name)
        }
        // A name it does not have changes nothing, says which there are, and leaves no menu open.
        let mark = stage.mark, refusal = try await desktop.attempt { .setValue(try $0.id("Colour"), "green") }
        guard case .unsupported(let why)? = refusal else { Issue.record("\(String(describing: refusal))"); return }
        #expect(why.contains("Red, Green, Blue"))
        #expect(try await desktop.attempt { .click(.element(try $0.id("Bystander"))) } == nil)
        try await stage.wait(for: "the next press", since: mark) { $0.kind == "pressed" }
        #expect(stage.records("picked", since: mark).isEmpty)
    }

    /// The Edit menu of TextEdit leads to Find, and that to another menu.
    @Test func aSubmenuOpens() async throws {
        let desktop = MacDesktop()
        try await waitUntilGone("TextEdit")
        defer { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.TextEdit").forEach { $0.forceTerminate() } }
        let file = URL.temporaryDirectory.appending(path: "submenu.txt")
        try Data("one two".utf8).write(to: file)
        _ = try await NSWorkspace.shared.open([file], withApplicationAt: URL(filePath: "/System/Applications/TextEdit.app"), configuration: .init())
        for _ in 0..<200 { if let s = try? await desktop.observe(.elements), s.app.bundleID == "com.apple.TextEdit", !s.app.windowTitle.isEmpty { break }; try await Task.sleep(for: .milliseconds(25)) }
        try await Task.sleep(for: .milliseconds(500))
        #expect(try await desktop.attempt { .click(.element(try $0.id("Edit"))) } == nil)
        _ = try await desktop.sees("Find")
        #expect(try await desktop.attempt { .click(.element(try $0.id("Find"))) } == nil)
        let s = try await desktop.sees("Find Next")
        #expect(try s.labelled("Find Next").role == "MenuItem")
        #expect(try await desktop.attempt { _ in .key(.escape) } == nil)
    }

    /// "C7" became "C7A1:B5" in a spreadsheet: a field inside a combo box got the focus twice, and lost its selection.
    @Test func aComboBoxIsSetAndNotAddedTo() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        for text in ["A1:B5", "C7", "long text with spaces"] {
            #expect(try await desktop.attempt { .setValue(try $0.id("Cell"), text) } == nil)
            var value: String?
            for _ in 0..<50 where value != text { value = try await desktop.observe(.elements).elements.first { $0.label == "Cell" }?.value; try await Task.sleep(for: .milliseconds(10)) }
            #expect(value == text)
        }
        _ = stage
    }

    @Test func soDoesOneOnAWebPage() async throws {
        let desktop = MacDesktop(), stage = try await Stage("web", in: desktop)
        for name in ["Large", "Medium"] {
            _ = try await desktop.sees("Size")
            let mark = stage.mark
            #expect(try await desktop.attempt { .setValue(try $0.id("Size"), name) } == nil)
            try await stage.wait(for: "the choice", since: mark) { $0.kind == "web" && $0.text(0) == "picked \(name)" }
        }
    }

    /// The slower paces show the pointer on its way, and arrive at the same place.
    @Test(arguments: Preferences.Pace.allCases) func everyPaceArrives(pace: Preferences.Pace) async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        var preferences = Preferences()
        preferences.pace = pace
        await desktop.apply(preferences)
        try await stage.run("reset")
        #expect(try await desktop.attempt { .hover(.element(try $0.id("Volume"))) } == nil)
        let mark = stage.mark, start = ContinuousClock.now
        #expect(try await desktop.attempt { .click(.element(try $0.id("Pad"))) } == nil)
        print("METRIC pace \(pace) click_ms=\((ContinuousClock.now - start) / .milliseconds(1))")
        try await stage.wait(for: "the click", since: mark) { $0.kind == "pad" && $0.words[0] == "up" }
        // The scene cuts off what comes after the point, and 99.99 is the middle too.
        let hit = try #require(stage.records("pad", since: mark).first).words.suffix(2).compactMap { Double($0) }
        #expect(hit.count == 2 && abs(hit[0] - 100) <= 1 && abs(hit[1] - 60) <= 1, "\(hit)")
    }
} }
