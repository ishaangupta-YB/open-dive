import Foundation
import OpenDiveCore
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

extension Stage {
    /// Waits until this scene is in front and its elements have stopped moving.
    func settle(in desktop: MacDesktop) async throws {
        var last: [UIElement] = []
        for _ in 0..<200 {
            let s = try await desktop.observe(.elements)
            let now = s.elements.map { e in
                var e = e
                e.id = ElementID(generation: 0, index: 0)
                return e
            }
            if s.app.processID == app.processID, now == last { return }
            last = now
            try await Task.sleep(for: .milliseconds(10))
        }
        throw ConformanceFailure("the scene never settled in front")
    }

    /// What the app was told a field holds, once that is `text`.
    func told(_ field: String, _ text: String) async throws -> String {
        var told = ""
        for _ in 0..<60 {
            told = try await value(field).seen
            if told == text { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        return told
    }

    /// What a field shows, once it shows `text`. Keys arrive a little later than they are sent.
    func settled(_ field: String, at text: String) async throws -> String {
        var shown = ""
        for _ in 0..<60 {
            shown = try await value(field).shown
            if shown == text { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        return shown
    }

    /// What the page itself has stored. Keys arrive a little later than they are sent.
    func webValue(expecting text: String) async throws -> String {
        var value = ""
        for _ in 0..<60 {
            let from = mark
            send("value")
            value = try await wait(for: "the web value", since: from) { $0.kind == "web" }.text(0)
            if value == "value " + text { break }
            try await Task.sleep(for: .milliseconds(25))
        }
        return String(value.dropFirst(6))
    }
}

/// The acceptance counts take minutes, so they run only when a commit says [full].
let isFullRun = ProcessInfo.processInfo.environment["CONTROL_FULL"] == "1"
func runs(_ short: Int, full: Int) -> Int { isFullRun ? full : short }

func milliseconds(since start: UInt64) -> Double { Double(uptime() - start) / 1e6 }

func percentile(_ values: [Double], _ p: Double) -> Double {
    let sorted = values.sorted()
    return sorted.isEmpty ? 0 : sorted[max(0, min(sorted.count - 1, Int((Double(sorted.count) * p).rounded(.up)) - 1))]
}

extension MacDesktop {
    /// One action on what the screen shows now. Returns the error instead of throwing it.
    @discardableResult
    nonisolated func attempt(_ action: @Sendable (Snapshot) throws -> Action) async throws -> DriverError? {
        let s = try await observe(.elements)
        do { try await perform(action(s), in: s); return nil } catch let error as DriverError {
            print("REFUSED \(error)") // a failed expectation shows only that there was one
            return error
        }
    }

    /// Waits until the snapshot has this element.
    nonisolated func sees(_ label: String) async throws -> Snapshot {
        var seen = ""
        for _ in 0..<200 {
            let s = try await observe(.elements)
            if s.elements.contains(where: { $0.label == label }) { return s }
            seen = s.outline(maxElements: 40)
            try await Task.sleep(for: .milliseconds(10))
        }
        throw ConformanceFailure("\(label) never appeared in\n\(seen)")
    }
}

extension Snapshot {
    func id(_ label: String) throws -> ElementID { try labelled(label).id }
    func center(_ label: String) throws -> Point<ScreenSpace> {
        guard let c = try labelled(label).frame?.center else { throw ConformanceFailure("\(label) has no frame") }
        return c
    }
}
