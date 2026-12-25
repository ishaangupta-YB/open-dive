import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

/// Found by the first real model on a real Mac: the name of a new folder could not be typed.
extension Live { @Suite struct FinderTests {
    /// Opens a folder of ours in Finder and waits until it is in front.
    private func open(_ folder: URL, in desktop: MacDesktop) async throws {
        try refuseBehindADialog()
        #expect(NSWorkspace.shared.open(folder))
        for _ in 0..<200 {
            if let s = try? await desktop.observe(.elements), s.app.bundleID == "com.apple.finder", s.app.windowTitle == folder.lastPathComponent { return }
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
        print("METRIC finder listed_focus=\(s.elements.filter(\.isFocused).map { "\($0.role) \($0.label) \($0.value ?? "nil")" })")
        for _ in 0..<3 {
            let app = AXUIElementCreateApplication(s.app.processID), e = AXTree.element(app, "AXFocusedUIElement")
            print("METRIC finder live_focus=\(e.map { "\(CFHash($0)) \(AXTree.copy($0, "AXRole") as? String ?? "?") value=\(AXTree.copy($0, "AXValue") as? String ?? "?") parent=\(AXTree.element($0, "AXParent").flatMap { AXTree.copy($0, "AXRole") as? String } ?? "?") frame=\(String(describing: AXTree.frame(of: $0)))" } ?? "none")")
        }
        #expect(try await desktop.attempt { _ in .type("Images") } == nil)
        #expect(try await desktop.attempt { _ in .key(.enter) } == nil)
        var names: [String] = []
        for _ in 0..<50 where names != ["Images"] { names = try FileManager.default.contentsOfDirectory(atPath: folder.path); try await Task.sleep(for: .milliseconds(20)) }
        #expect(names == ["Images"])
    }
} }
