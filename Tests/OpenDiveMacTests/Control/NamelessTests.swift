import AppKit
import ApplicationServices
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

@Suite struct FinderReadTests {
    @Test func keepsAnAnswerThatWouldDisappearOnASecondRead() {
        var reads: [Int] = []
        let answer = AXTree.firstRead([1, 2, 3]) { candidate -> String? in
            reads.append(candidate)
            return reads == [1, 2] ? "answer" : nil
        }
        #expect(answer == "answer")
        #expect(reads == [1, 2])
    }

    @Test func returnsNilWhenNoCandidateAnswers() {
        let answer = AXTree.firstRead([1, 2]) { _ -> String? in nil }
        #expect(answer == nil)
    }

    @Test func doesNotReadAnEmptyList() {
        let answer = AXTree.firstRead([Int]()) { _ -> String? in
            Issue.record("Read an empty list")
            return nil
        }
        #expect(answer == nil)
    }
}

extension Live.FinderTests {
    /// Found by the gate, twice: after folders were made and named in a list, the row of some other file had no address any more.
    @Test func recycledRowsKeepTheirNames() async throws {
        let names = ["beach 2.png", "beach.png", "budget-2025.csv", "budget.csv", "letter copy.txt", "letter.txt", "logo.png", "notes.txt", "setup-old.zip", "setup.zip"]
        let desktop = MacDesktop()
        var found = 0
        for round in 1...5 {
            let folder = URL.temporaryDirectory.appending(path: "Rows \(UUID().uuidString.prefix(4))")
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(at: folder.appending(path: "Old letters"), withIntermediateDirectories: true)
            for name in names { try Data(name.utf8).write(to: folder.appending(path: name)) }
            try await open(folder, in: desktop)
            _ = try await desktop.attempt { _ in .key(.character("2"), modifiers: .command) }
            try await Task.sleep(for: .milliseconds(700))
            for name in ["Images", "Documents", "Tables", "Downloads"] {
                _ = try await desktop.attempt { _ in .key(.character("n"), modifiers: [.command, .shift]) }
                try await Task.sleep(for: .milliseconds(700))
                _ = try await desktop.attempt { s in
                    guard let field = s.elements.first(where: { $0.isFocused && $0.role == "TextField" }) else { throw DriverError.noSuchTarget }
                    return round % 2 == 0 ? .type(name) : .setValue(field.id, name)
                }
                _ = try await desktop.attempt { _ in .key(.enter) }
                try await Task.sleep(for: .milliseconds(900))
            }
            let s = try await desktop.observe(.elements)
            let bad = s.elements.filter { $0.role == "TextField" && $0.entry == nil && !$0.isFocused }
            for e in bad {
                found += 1
                guard let live = AXTree.live(at: e.frame!.center) else { continue }
                var list: CFArray?
                AXUIElementCopyAttributeNames(live.handle.ref, &list)
                let facts = ((list as? [String]) ?? []).map { "\($0)=\(AXTree.copy(live.handle.ref, $0).map { "\($0)".prefix(50) } ?? "nil")" }
                print("METRIC nameless \(round): \(e.value ?? "nil") hit \(live.role) \(live.label) url \(String(describing: AXTree.copy(live.handle.ref, "AXURL"))) \(facts)")
                print("METRIC nameless parents: \(live.handle.ref.ancestors.prefix(4).map { "\(AXTree.copy($0, "AXRole") ?? "" as CFString)" })")
            }
            #expect(names.allSatisfy { name in s.elements.contains { $0.label == name && $0.entry != nil } }, "round \(round): \(bad.map { $0.value ?? "" })")
        }
        print("METRIC nameless: \(found) in 5 rounds")
        _ = try await desktop.attempt { _ in .key(.character("1"), modifiers: .command) }
    }

    /// The way out for a row without an address, on rows that have one, so that both can be compared.
    @Test func theNeighboursKnowTheFolder() async throws {
        let folder = URL.temporaryDirectory.appending(path: "Neighbours \(UUID().uuidString.prefix(4))"), desktop = MacDesktop()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appending(path: "Documents"), withIntermediateDirectories: true)
        for name in ["a.txt", "b.txt"] { try Data(name.utf8).write(to: folder.appending(path: name)) }
        try await open(folder, in: desktop)
        for view in ["2", "3"] {
            _ = try await desktop.attempt { _ in .key(.character(Character(view)), modifiers: .command) }
            try await Task.sleep(for: .milliseconds(900))
            let s = try await desktop.observe(.elements)
            for name in ["a.txt", "Documents"] {
                let e = try #require(s.elements.first { $0.label == name && [.file(in: folder.lastPathComponent), .folder(in: folder.lastPathComponent)].contains($0.entry) })
                let live = try #require(AXTree.live(at: e.frame!.center)).handle.ref
                let known = try #require(AXTree.copy(live, "AXURL") as? URL), guessed = try #require(Finder.addressByNeighbours(of: live, named: name), "\(name) in view \(view)")
                #expect(FileID(known.path) == FileID(guessed.path) && known.hasDirectoryPath == guessed.hasDirectoryPath)
                #expect(Finder.addressByNeighbours(of: live, named: "not there.txt") == nil)
            }
        }
        _ = try await desktop.attempt { _ in .key(.character("1"), modifiers: .command) }
    }
}
