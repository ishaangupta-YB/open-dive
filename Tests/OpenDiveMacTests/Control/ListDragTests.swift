import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

/// Found by the gate: in Finder's list view the drop was called off at the last moment.
extension Live.FinderTests {
    @Test func filesAreDraggedInListView() async throws {
        let folder = URL.temporaryDirectory.appending(path: "List test \(UUID().uuidString.prefix(4))"), files = FileManager.default
        try files.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
        defer { try? files.removeItem(at: folder) }
        for name in ["a.txt", "b.txt"] { try Data(name.utf8).write(to: folder.appending(path: name)) }
        let desktop = MacDesktop()
        try await open(folder, in: desktop)
        #expect(try await desktop.attempt { _ in .key(.character("2"), modifiers: .command) } == nil)
        try await Task.sleep(for: .milliseconds(900))
        /// In a list the name is what a text field holds, and the row around it has none.
        func entry(_ name: String, _ s: Snapshot) throws -> UIElement { try #require(s.elements.first { $0.label == name || $0.value == name }, "\(name) in \(s.outline())") }
        for name in ["a.txt", "b.txt"] {
            let s = try await desktop.observe(.elements), from = try entry(name, s), to = try entry("Images", s)
            print("METRIC list from \(from.role) \(from.label)=\(from.value ?? "nil") \(from.frame!) to \(to.role) \(to.label)=\(to.value ?? "nil") \(to.frame!) enabled=\(to.isEnabled) row=\(s.neighbours(of: to).map { "\($0.role) \($0.label)=\($0.value ?? "nil")" })")
            var why = "none"
            do { try await desktop.perform(.drag(from: .element(from.id), to: .element(to.id)), in: s) } catch { why = "\(error)" }
            print("METRIC list drag \(name): \(why)")
            try await Task.sleep(for: .milliseconds(700))
            #expect(files.fileExists(atPath: folder.appending(path: "Images/\(name)").path), "\(name) did not arrive")
        }
        _ = try await desktop.attempt { _ in .key(.character("1"), modifiers: .command) }
    }
}
