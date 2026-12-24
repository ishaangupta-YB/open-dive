import Foundation
import OpenDiveMac
import OpenDiveTestKit

/// The clock the fixture logs with, and the one behind an event's own timestamp.
func uptime() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

/// One control scene, a pipe to command it, and what it logged about what really happened to it.
final class Stage: Sendable {
    struct Record: Sendable {
        var kind: String, at: UInt64, words: [String]
        init?(_ line: String) {
            let parts = line.split(separator: " ").map(String.init)
            guard parts.count > 1, let at = UInt64(parts[1]) else { return nil }
            kind = parts[0]
            self.at = at
            words = Array(parts.dropFirst(2))
        }
        /// Undoes the fixture's `quoted`.
        func text(_ i: Int) -> String { words[i].replacingOccurrences(of: "|", with: "").removingPercentEncoding ?? "?" }
    }

    let app = FixtureApp()
    private let path = NSTemporaryDirectory() + "opendive-\(UUID().uuidString)"
    private let pipe: Int32

    init(_ scene: String, in desktop: MacDesktop) async throws {
        mkfifo(path, 0o600)
        pipe = open(path, O_RDWR) // both, so neither side waits for the other
        try await app.start(scene, [path], in: desktop)
    }

    deinit {
        app.stop()
        close(pipe)
        unlink(path)
    }

    /// Runs on the scene's main thread, `ms` from now.
    func send(_ command: String, after ms: Double = 0) {
        let line = (ms > 0 ? "after \(ms) " : "") + command + "\n"
        _ = line.withCString { write(pipe, $0, strlen($0)) }
    }

    /// Everything logged since `mark`.
    func records(_ kind: String? = nil, since mark: Int = 0) -> [Record] {
        app.log.dropFirst(mark).compactMap(Record.init).filter { kind == nil || $0.kind == kind }
    }

    var mark: Int { app.log.count }

    @discardableResult
    func wait(for what: String, since mark: Int = 0, seconds: Double = 5, _ match: (Record) -> Bool) async throws -> Record {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while true {
            if let hit = records(since: mark).first(where: match) { return hit }
            guard ContinuousClock.now < deadline else { throw ConformanceFailure("the scene never logged \(what)") }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Sends a command and returns once the scene has carried it out.
    func run(_ command: String) async throws {
        let from = mark, done = command.replacingOccurrences(of: " ", with: "_")
        send(command)
        try await wait(for: done, since: from) { $0.kind == "did" && $0.words.first == done }
    }

    /// The text a field shows, and the text its app was told about.
    func value(_ field: String) async throws -> (shown: String, seen: String) {
        let from = mark
        send("value \(field)")
        let r = try await wait(for: "the value of \(field)", since: from) { $0.kind == "value" && $0.words.first == field }
        return (r.text(1), r.text(2))
    }
}
