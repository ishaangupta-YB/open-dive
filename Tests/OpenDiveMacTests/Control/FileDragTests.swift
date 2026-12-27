import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

/// What Finder's views say about files, and what a drag of files takes along. The disk is the judge.
extension Live.FinderTests {
    private enum View: Int, CaseIterable { case icons = 1, list, columns, gallery }

    private func folder(_ folders: [String], _ files: [String]) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: "File drag \(UUID().uuidString.prefix(4))")
        for name in folders { try FileManager.default.createDirectory(at: folder.appending(path: name), withIntermediateDirectories: true) }
        for name in files { try Data(name.utf8).write(to: folder.appending(path: name)) }
        return folder
    }
    private func show(_ view: View, in desktop: MacDesktop) async throws {
        _ = try await desktop.attempt { _ in .key(.character(Character("\(view.rawValue)")), modifiers: .command) }
        try await Task.sleep(for: .milliseconds(900))
    }
    private func file(_ name: String, _ s: Snapshot, in place: URL) throws -> UIElement {
        try #require(s.elements.first { $0.label == name && $0.role != "Row" && [.file(in: place.lastPathComponent), .folder(in: place.lastPathComponent)].contains($0.entry) }, "\(name) in \(s.outline())")
    }
    private func why(_ action: Action, _ s: Snapshot, _ desktop: MacDesktop) async -> String? {
        do { try await desktop.perform(action, in: s); return nil } catch { print("METRIC refused: \(error)"); return "\(error)" }
    }

    @Test func everyViewNamesFilesAndFolders() async throws {
        let folder = try folder(["Documents", "Thing.app"], ["a.txt"]), desktop = MacDesktop()
        defer { try? FileManager.default.removeItem(at: folder) }
        try await open(folder, in: desktop)
        for view in View.allCases {
            try await show(view, in: desktop)
            let s = try await desktop.observe(.elements), here = folder.lastPathComponent
            #expect(try file("a.txt", s, in: folder).entry == .file(in: here), "\(view)")
            #expect(try file("Documents", s, in: folder).entry == .folder(in: here), "\(view)")
            let app = try file("Thing", s, in: folder)
            #expect(app.entry == .file(in: here) && app.value == "Thing.app", "\(view)")
            #expect(s.elements.contains { $0.label == "Documents" && $0.entry == .sidebar }, "\(view)")
            #expect(!s.elements.contains { $0.entry == .sidebar && $0.label == "a.txt" }, "\(view)")
            print("METRIC finder \(view): \(s.outline().split(separator: "\n").filter { $0.contains(" file") || $0.contains(" folder") || $0.contains("sidebar") }.count) of \(s.elements.count) lines are entries")
        }
        try await show(.icons, in: desktop)
    }

    @Test(arguments: [1, 2, 3]) func theChosenOnesTravelAndNothingElse(view: Int) async throws {
        let folder = try folder(["Documents", "Images"], ["a.txt", "a copy.txt", "b.txt", "c.png"]), desktop = MacDesktop()
        defer { try? FileManager.default.removeItem(at: folder) }
        func exists(_ path: String) -> Bool { FileManager.default.fileExists(atPath: folder.appending(path: path).path) }
        try await open(folder, in: desktop)
        try await show(View(rawValue: view)!, in: desktop)
        var s = try await desktop.observe(.elements)
        #expect(await why(.click(.element(try file("a.txt", s, in: folder).id)), s, desktop) == nil)
        try await Task.sleep(for: .milliseconds(300))
        s = try await desktop.observe(.elements)
        #expect(await why(.click(.element(try file("a copy.txt", s, in: folder).id), modifiers: .command), s, desktop) == nil)
        try await Task.sleep(for: .milliseconds(300))
        s = try await desktop.observe(.elements)
        #expect(Set(s.elements.filter { $0.isSelected && $0.role != "Row" && $0.entry == .file(in: folder.lastPathComponent) }.map(\.label)) == ["a.txt", "a copy.txt"])
        #expect(!s.outline().contains(#""" selected"#), "something chosen has no name in \(s.outline())")
        #expect(try await desktop.observe(.full()).notes.contains { $0.hasPrefix("Dragging one selected file") })
        #expect(await why(.drag(from: .element(try file("a.txt", s, in: folder).id), to: .element(try file("Documents", s, in: folder).id)), s, desktop) == nil)
        #expect(exists("Documents/a.txt") && exists("Documents/a copy.txt") && exists("b.txt") && exists("c.png") && exists("Images"))
        s = try await desktop.observe(.elements)
        #expect(Set(s.moves.map(\.name)) == ["a.txt", "a copy.txt"])
        #expect(s.moves.allSatisfy { $0.now == "\(folder.lastPathComponent)/Documents" && $0.from == folder.lastPathComponent })
        // Its folder moves on, and the files with it.
        try FileManager.default.moveItem(at: folder.appending(path: "Documents"), to: folder.appending(path: "Images/Documents"))
        #expect(try await desktop.observe(.elements).moves.allSatisfy { $0.now == "\(folder.lastPathComponent)/Images/Documents" })
        // Put back, it was not moved.
        try FileManager.default.moveItem(at: folder.appending(path: "Images/Documents/a.txt"), to: folder.appending(path: "a.txt"))
        #expect(try await desktop.observe(.elements).moves.map(\.name) == ["a copy.txt"])
        try await show(.icons, in: desktop)
    }

    @Test func aDropThatCannotWorkSaysSo() async throws {
        let folder = try folder(["Documents"], ["a.txt", "b.txt"]), desktop = MacDesktop()
        defer { try? FileManager.default.removeItem(at: folder) }
        try await open(folder, in: desktop)
        try await show(.list, in: desktop)
        var s = try await desktop.observe(.elements)
        let onto = await why(.drag(from: .element(try file("a.txt", s, in: folder).id), to: .element(try file("b.txt", s, in: folder).id)), s, desktop)
        #expect(onto?.contains("not a folder") == true)
        // Somebody chose more since the look: everything would go along.
        #expect(await why(.click(.element(try file("a.txt", s, in: folder).id)), s, desktop) == nil)
        try await Task.sleep(for: .milliseconds(300))
        s = try await desktop.observe(.elements)
        let old = s
        #expect(await why(.key(.character("a"), modifiers: .command), s, desktop) == nil)
        try await Task.sleep(for: .milliseconds(300))
        let changed = await why(.drag(from: .element(try file("a.txt", old, in: folder).id), to: .element(try file("Documents", old, in: folder).id)), old, desktop)
        #expect(changed != nil)
        s = try await desktop.observe(.elements)
        let itself = await why(.drag(from: .element(try file("a.txt", s, in: folder).id), to: .element(try file("Documents", s, in: folder).id)), s, desktop)
        #expect(itself?.contains("one of the chosen items itself") == true)
        #expect(s.moves.isEmpty && FileManager.default.fileExists(atPath: folder.appending(path: "a.txt").path))
        try await show(.icons, in: desktop)
    }

    /// Finder asks before it replaces a file. That is no arrival.
    @Test func aQuestionIsNoSuccess() async throws {
        let folder = try folder(["Documents"], ["a.txt", "Documents/a.txt"]), desktop = MacDesktop()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("old".utf8).write(to: folder.appending(path: "Documents/a.txt"))
        try await open(folder, in: desktop)
        try await show(.list, in: desktop)
        var s = try await desktop.observe(.elements)
        let asked = await why(.drag(from: .element(try file("a.txt", s, in: folder).id), to: .element(try file("Documents", s, in: folder).id)), s, desktop)
        #expect(asked?.contains("asking") == true, "\(asked ?? "nothing")")
        s = try await desktop.observe(.elements)
        print("METRIC finder question: \(s.outline())")
        #expect(s.moves.isEmpty)
        // Escape does not close it, and left open it lies over everybody's tests.
        let stop = try s.id("Stop")
        #expect(await why(.click(.element(stop)), s, desktop) == nil)
        // Once, in a full run on 2026-12-27, Finder ignored the press on a box that had just come up. The box then lay over every test after this one.
        for look in 1...90 where s.app.windowTitle != folder.lastPathComponent {
            try await Task.sleep(for: .milliseconds(50))
            s = try await desktop.observe(.elements)
            if look % 30 == 0, let stop = try? s.id("Stop") { print("METRIC finder question: pressed again"); _ = await why(.click(.element(stop)), s, desktop) }
        }
        #expect(s.app.windowTitle == folder.lastPathComponent, "still in front: \(s.outline())")
        #expect(try String(contentsOf: folder.appending(path: "Documents/a.txt"), encoding: .utf8) == "old")
        try await show(.icons, in: desktop)
    }

    /// ⌘C, open the folder, ⌥⌘V: the way for a folder that is not on the screen.
    @Test func cutAndPasteIsKnownToo() async throws {
        let folder = try folder(["Documents"], ["a.txt", "b.txt", "c.txt"]), desktop = MacDesktop()
        defer { try? FileManager.default.removeItem(at: folder) }
        try await open(folder, in: desktop)
        for (name, modifiers) in [("a.txt", Modifiers()), ("b.txt", .command), ("a.txt", []), ("c.txt", .command), ("b.txt", .command), ("a.txt", [])] {
            let s = try await desktop.observe(.elements)
            #expect(await why(.click(.element(try file(name, s, in: folder).id), modifiers: modifiers), s, desktop) == nil)
        }
        var s = try await desktop.observe(.elements)
        #expect(s.elements.filter { $0.isSelected && $0.entry == .file(in: folder.lastPathComponent) }.map(\.label) == ["a.txt"], "the others were still chosen")
        #expect(await why(.key(.character("c"), modifiers: .command), s, desktop) == nil)
        try await open(folder.appending(path: "Documents"), in: desktop)
        s = try await desktop.observe(.elements)
        #expect(await why(.key(.character("v"), modifiers: [.command, .option]), s, desktop) == nil)
        #expect(try await desktop.observe(.elements).moves.map(\.name) == ["a.txt"])
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Documents/a.txt").path))
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "a.txt").path))
    }

    /// Found by the gate: right after a folder was made and named, one file was "a control" without a name.
    @Test(arguments: [1, 2]) func noNameIsMissingWhileFoldersAreMade(view: Int) async throws {
        let names = ["beach 2.png", "beach.png", "budget.csv", "letter copy.txt", "letter.txt", "logo.png", "notes.txt", "setup.zip"]
        let folder = try folder(["Old letters"], names), desktop = MacDesktop()
        defer { try? FileManager.default.removeItem(at: folder) }
        try await open(folder, in: desktop)
        try await show(View(rawValue: view)!, in: desktop)
        var looks = 0, missing: [String] = []
        func watch(_ time: Duration) async throws {
            let end = ContinuousClock.now + time
            while ContinuousClock.now < end {
                for detail in [ObservationDetail.elements, .full()] {
                    let s = try await desktop.observe(detail)
                    looks += 1
                    for e in s.elements where e.label.isEmpty && !e.isFocused && ["TextField", "StaticText", "Image"].contains(e.role) { missing.append("\(looks) \(detail == .elements ? "elements" : "full") \(e)") }
                    let lost = names.filter { name in !s.elements.contains { $0.label == name && $0.entry != nil } }
                    // A window may be too low for all of them, and then it has to say so.
                    if !lost.isEmpty, s.moreAbove.isEmpty, s.moreBelow.isEmpty { missing.append("\(looks) lost \(lost) partial=\(s.isPartial) \(s.outline().split(separator: "\n").filter { $0.contains(" file") })") }
                }
            }
        }
        for name in ["Images", "Documents", "Tables"] {
            _ = try await desktop.attempt { _ in .key(.character("n"), modifiers: [.command, .shift]) }
            try await watch(.milliseconds(900))
            _ = try await desktop.attempt { _ in .type(name) }
            _ = try await desktop.attempt { _ in .key(.enter) }
            try await watch(.milliseconds(1200))
        }
        for (i, name) in ["beach 2.png", "beach.png", "logo.png"].enumerated() {
            let now = try await desktop.observe(.elements)
            _ = await why(.click(.element(try file(name, now, in: folder).id), modifiers: i == 0 ? [] : .command), now, desktop)
            try await watch(.milliseconds(300))
        }
        for line in missing.prefix(12) { print("METRIC missing: \(line.prefix(600))") }
        #expect(missing.isEmpty, "\(missing.count) in \(looks) looks")
        try await show(.icons, in: desktop)
    }

    /// The gate did it with keys alone, and ⌥⌘V moved nothing.
    @Test(arguments: [1, 2]) func cutAndPasteWithKeysAlone(view: Int) async throws {
        let folder = try folder(["Images"], ["a.txt", "b.txt"]), desktop = MacDesktop()
        defer { try? FileManager.default.removeItem(at: folder) }
        try await open(folder, in: desktop)
        try await show(View(rawValue: view)!, in: desktop)
        func now() async throws -> Snapshot { try await desktop.observe(.elements) }
        for (name, key) in [("a.txt", "c"), ("Images", "")] {
            let s = try await now()
            #expect(await why(.click(.element(try file(name, s, in: folder).id)), s, desktop) == nil)
            if !key.isEmpty {
                let old = NSPasteboard.general.changeCount
                #expect(await why(.key(.character("c"), modifiers: .command), try await now(), desktop) == nil)
                print("METRIC copied \(old) to \(NSPasteboard.general.changeCount)")
            }
        }
        #expect(await why(.key(.down, modifiers: .command), try await now(), desktop) == nil)
        for _ in 0..<100 where try await now().app.windowTitle != "Images" { try await Task.sleep(for: .milliseconds(20)) }
        let s = try await now()
        print("METRIC paste into \(s.app.windowTitle), focus \(s.elements.first(where: \.isFocused).map { "\($0.role) \($0.label)" } ?? "none")")
        let before = NSPasteboard.general.changeCount, types = NSPasteboard.general.types?.map(\.rawValue) ?? []
        let failed = await why(.key(.character("v"), modifiers: [.command, .option]), s, desktop)
        print("METRIC paste \(view): \(failed ?? "done"), clipboard \(before) \(types)")
        #expect(failed == nil)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "Images/a.txt").path))
        try await show(.icons, in: desktop)
    }

    /// Finder's Edit menu tells of "Move Item Here" all the time, and shows it only while ⌥ is held.
    @Test func hiddenEntriesOfAMenuAreNotListed() async throws {
        let folder = try folder(["Images"], ["a.txt"]), desktop = MacDesktop()
        defer { try? FileManager.default.removeItem(at: folder) }
        try await open(folder, in: desktop)
        var s = try await desktop.observe(.elements)
        #expect(await why(.click(.element(try file("a.txt", s, in: folder).id)), s, desktop) == nil)
        #expect(await why(.key(.character("c"), modifiers: .command), try await desktop.observe(.elements), desktop) == nil)
        s = try await desktop.observe(.elements)
        // Into a folder that is chosen and not open: nothing can move, and the reason is said.
        #expect(await why(.click(.element(try file("Images", s, in: folder).id)), s, desktop) == nil)
        #expect(await why(.key(.character("v"), modifiers: [.command, .option]), try await desktop.observe(.elements), desktop)?.contains("folder that is open") == true)
        s = try await desktop.observe(.elements)
        let edit = try #require(s.elements.filter { $0.role == "MenuBarItem" }[safe: 3])
        #expect(await why(.click(.element(edit.id)), s, desktop) == nil)
        try await Task.sleep(for: .milliseconds(500))
        s = try await desktop.observe(.elements)
        let entries = s.elements.filter { $0.role == "MenuItem" && $0.frame?.size.isEmpty == false }
        print("METRIC menu \(entries.map(\.label))")
        #expect(entries.count > 5 && Set(entries.map(\.frame)).count == entries.count)
        _ = await why(.key(.escape), s, desktop)
    }
}
