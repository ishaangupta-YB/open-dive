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
        let s = try await desktop.sees("a.txt")
        for e in s.elements where ["a.txt", "b.txt", "Images"].contains(e.label) || e.role == "Row" { print("METRIC list \(e.id) \(e.role) \(e.label)=\(e.value ?? "nil") parent=\(e.parent ?? -1) \(e.frame.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.size.width))x\(Int($0.size.height))" } ?? "-")") }
        for name in ["a.txt", "b.txt"] {
            _ = try await desktop.sees(name)
            let error = try await desktop.attempt { .drag(from: .element(try $0.id(name)), to: .element(try $0.id("Images"))) }
            print("METRIC list drag \(name): \(String(describing: error))")
            try await Task.sleep(for: .milliseconds(700))
            #expect(files.fileExists(atPath: folder.appending(path: "Images/\(name)").path), "\(name) did not arrive")
        }
        _ = try await desktop.attempt { _ in .key(.character("1"), modifiers: .command) }
    }
}
