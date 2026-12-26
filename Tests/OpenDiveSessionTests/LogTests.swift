import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import Testing
@testable import OpenDiveSession

@Suite(.timeLimit(.minutes(1))) struct LogTests {
    static func files(in folder: URL) -> [String: Data] {
        var out: [String: Data] = [:]
        // Not an enumerator: on a Mac an empty one of those throws, which ends the whole run.
        for name in FileManager.default.subpaths(atPath: folder.path) ?? [] {
            if let data = try? Data(contentsOf: folder.appending(path: name)), !name.isEmpty { out[name] = data }
        }
        return out
    }
    static let picture = Screenshot(data: Data("PICTUREBYTES".utf8), mimeType: "image/jpeg", viewport: Viewport(screen: Rect(x: 0, y: 0, width: 10, height: 10), image: Size(width: 10, height: 10))!)

    static func session(folder: URL, _ change: (inout Preferences) -> Void = { _ in }) async -> (Bench, SessionState) {
        let bench = Bench([{ h in [.action(.type("dear diary", into: h.find("Body"))), .action(.setValue(h.lastSnapshot.elements[0].id, "x"))] },
                           { h in [.action(.setValue(h.lastSnapshot.elements[0].id, "a private value"))] }, { h in [.action(.click(h.find("Send")))] },
                           finish("Not sent to ann@example.com, code 482913.")], items: LiveSessionTests.page, folder: folder, change)
        await bench.desk.configure { $0.screenshot = picture }
        await bench.session.send(.submit("write \"dear diary\" and send it to ann@example.com, my password is hunter2"))
        let question = await bench.until { $0.phase == .review }.question!
        await bench.session.send(.answer(question.id, .denied))
        return (bench, await bench.until { !$0.hasTask })
    }

    /// S-31: what is on disk afterwards, and what is not.
    @Test func aSessionLeavesOnlyRedactedText() async throws {
        let folder = MemoryTests.folder()
        #expect(Self.files(in: folder).isEmpty)
        let (bench, end) = await Self.session(folder: folder)
        #expect(!end.isRecording)
        let files = Self.files(in: folder)
        let day = Date().formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
        #expect(Set(files.keys) == ["memory.json", "session.lock", "log/\(day).jsonl"])
        for (name, data) in files {
            for secret in ["PICTUREBYTES", "hunter2", "a private value"] { #expect(!String(decoding: data, as: UTF8.self).contains(secret), "\(secret) in \(name)") }
            #expect(MemoryTests.permissions(folder.path + "/" + name) == 0o600)
        }
        let log = String(decoding: files["log/\(day).jsonl"]!, as: UTF8.self)
        for secret in ["dear diary", "ann@example.com", "482913"] { #expect(!log.contains(secret), "\(secret)") }
        #expect(MemoryTests.permissions(folder.path + "/log") == 0o700)

        let records = await bench.session.records()
        #expect(records.map(\.step) == ["Finished", "Pressed “Send”", "Set “Body” to 15 characters", "Set “Body” to 1 character", "Wrote 10 characters in “Body”"], "\(records)")
        #expect(records.map(\.app) == ["", "Notes", "Notes", "Notes", "Notes"])
        #expect(records[1].outcome == "Refused: the user did not approve" && records[4].outcome == "Done")
        #expect(records[0].instruction == "write [text] and send it to [address], my password is [hidden]")

        try await bench.session.clear()
        #expect(await bench.session.records().isEmpty)
        #expect(Set(Self.files(in: folder).keys) == ["memory.json", "session.lock"])
    }

    @Test func recordingForDebuggingIsChosenShownAndCleared() async throws {
        let folder = MemoryTests.folder()
        let (bench, end) = await Self.session(folder: folder) { $0.recordsForDebugging = true }
        #expect(end.isRecording)
        let recorded = Self.files(in: folder).filter { $0.key.hasPrefix("debug/") }
        #expect(recorded.count == 8 && recorded.contains { $0.key.hasSuffix(".jpg") && $0.value == Self.picture.data })
        for name in recorded.keys { #expect(MemoryTests.permissions(folder.path + "/" + name) == 0o600) }
        try await bench.session.clear()
        #expect(!Self.files(in: folder).contains { $0.key.hasPrefix("debug") || $0.key.hasPrefix("log") })
    }

    @Test func theLogDeletesItselfAndZeroDaysKeepsNone() async throws {
        let folder = PrivateFolder(url: MemoryTests.folder()), log = ActionLog(folder: folder), now = Date()
        for days in [0, 1, 29, 30, 31, 400] {
            try log.add(ActionRecord(date: now.addingTimeInterval(-86_400 * Double(days)), app: "A", step: "\(days) days ago", outcome: "Done", instruction: "x"))
            try log.record([.user("x")], task: UUID(), began: now.addingTimeInterval(-86_400 * Double(days)), turn: 1)
        }
        try log.deleteOld(keeping: 30, now: now)
        #expect(log.records().map(\.step) == ["0 days ago", "1 days ago", "[number] days ago"] || log.records().map(\.step) == ["0 days ago", "1 days ago", "29 days ago"])
        #expect(folder.names(in: "debug").count == 3)
        // The next task cleans up as well, and writes nothing.
        let bench = Bench([finish("ok")], folder: folder.url) { $0.logDays = 0 }
        _ = await bench.run("x")
        #expect(await bench.session.records().isEmpty && folder.names(in: "debug").isEmpty)
    }

    @Test(arguments: [
        ("log in with password: hunter2 now", "log in with password: [hidden] now"), ("the PIN is 1234", "the PIN is [hidden]"), ("use key sk-ant-REDACTED", "use key [hidden]"),
        ("pay with 4111-1111-1111-1111", "pay with [number]"), ("call +49 170 1234567", "call [number]"), ("write to Ann <ann@x.org>", "write to Ann <[address]>"),
        ("open https://u:p@bank.example/a?token=b", "open https://bank.example"), ("write “see you at 5” in Notes", "write [text] in Notes"), ("tidy the 3 folders by 10:30", "tidy the 3 folders by 10:30"),
        ("reset my password for the shop", "reset my password for the shop"),
    ])
    func redaction(text: String, kept: String) { #expect(Redaction.log(text) == kept) }
}
