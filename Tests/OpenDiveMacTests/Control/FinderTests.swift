import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

/// Found by the first real model on a real Mac: the name of a new folder could not be typed.
extension Live { @Suite struct FinderTests {
    /// Every test left its window open. A dozen of them, one half-transparent over the other, made every picture of the screen
    /// take 180 ms instead of 36, and the tests after these failed. "T" is what Finder shows once a test's folder is gone.
    private func closeWhatTestsLeft() {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return }
        for window in AXTree.copy(AXUIElementCreateApplication(finder.processIdentifier), "AXWindows") as? [AXUIElement] ?? [] {
            let title = AXTree.copy(window, "AXTitle") as? String ?? ""
            guard ["T", "AirDrop"].contains(title) || ["Finder test ", "Drag test ", "File drag ", "List test ", "Rows ", "Neighbours "].contains(where: title.hasPrefix) else { continue }
            if let button = AXTree.element(window, "AXCloseButton") { AXUIElementPerformAction(button, "AXPress" as CFString) }
        }
    }

    /// Opens a folder of ours in Finder and waits until it is in front.
    func open(_ folder: URL, in desktop: MacDesktop) async throws {
        try refuseBehindADialog()
        closeWhatTestsLeft()
        #expect(NSWorkspace.shared.open(folder))
        for _ in 0..<200 {
            if let s = try? await desktop.observe(.elements), s.app.bundleID == "com.apple.finder", s.app.windowTitle == folder.lastPathComponent {
                try await Task.sleep(for: .milliseconds(700)) // the list takes the focus a moment later
                return
            }
            try await Task.sleep(for: .milliseconds(25))
        }
        throw ConformanceFailure("Finder never showed the folder")
    }

    @Test func aNewFolderGetsItsName() async throws {
        let folder = URL.temporaryDirectory.appending(path: "Finder test \(UUID().uuidString.prefix(4))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let desktop = MacDesktop()
        try await open(folder, in: desktop)
        #expect(try await desktop.attempt { _ in .key(.character("n"), modifiers: [.command, .shift]) } == nil)
        for _ in 0..<100 where try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(600))
        let s = try await desktop.observe(.elements)
        #expect(s.elements.contains { $0.isFocused && $0.role == "TextField" }, "the name being edited is not listed")
        #expect(try await desktop.attempt { _ in .type("Images") } == nil)
        #expect(try await desktop.attempt { _ in .key(.enter) } == nil)
        var names: [String] = []
        for _ in 0..<50 where names != ["Images"] { names = try FileManager.default.contentsOfDirectory(atPath: folder.path); try await Task.sleep(for: .milliseconds(20)) }
        #expect(names == ["Images"])
    }
} }

extension Live.FinderTests {
    /// Three files, one after the other: every drop changes what stands in the row of the next one.
    @Test func filesAreDraggedIntoAFolder() async throws {
        let folder = URL.temporaryDirectory.appending(path: "Drag test \(UUID().uuidString.prefix(4))"), files = FileManager.default
        try files.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        for name in ["a.txt", "b.txt", "c.txt"] { try Data(name.utf8).write(to: folder.appending(path: name)) }
        let desktop = MacDesktop()
        try await open(folder, in: desktop)
        for name in ["a.txt", "b.txt", "c.txt"] {
            _ = try await desktop.sees(name)
            #expect(try await desktop.attempt { .drag(from: .element(try $0.id(name)), to: .element(try $0.id("Images"))) } == nil)
            for _ in 0..<100 where !files.fileExists(atPath: folder.appending(path: "Images/\(name)").path) { try await Task.sleep(for: .milliseconds(20)) }
            #expect(files.fileExists(atPath: folder.appending(path: "Images/\(name)").path), "\(name) did not arrive")
        }
    }
}
