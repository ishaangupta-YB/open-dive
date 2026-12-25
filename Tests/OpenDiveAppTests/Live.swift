import Foundation
import Synchronization
import Testing

/// Parent of the app's tests that need the real screen, as in OpenDiveMacTests: one after the other, and only when asked for.
@Suite(.serialized, .timeLimit(.minutes(5)), .enabled(if: ProcessInfo.processInfo.environment["OPENDIVE_LIVE_DESKTOP"] != nil))
enum Live {}

/// The app's windows on a scripted session, in a process of their own (`Fixtures/App`).
final class StageApp: Sendable {
    private struct Running: @unchecked Sendable { let process: Process, input: FileHandle }
    private let running: Running
    private let text = Mutex("")

    /// Every line it wrote. Commands start with "command ".
    var lines: [String] { text.withLock { $0.split(separator: "\n").map(String.init) } }
    var processID: pid_t { running.process.processIdentifier }

    init(_ example: String, _ place: String? = nil) async throws {
        let process = Process(), out = Pipe(), input = Pipe()
        process.executableURL = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../.build/debug/OpenDiveStage").standardizedFileURL
        process.arguments = [example] + (place.map { [$0] } ?? [])
        process.standardOutput = out
        process.standardInput = input
        running = Running(process: process, input: input.fileHandleForWriting)
        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let new = String(decoding: h.availableData, as: UTF8.self)
            guard let self, !new.isEmpty else { h.readabilityHandler = nil; return }
            text.withLock { $0 += new }
        }
        try process.run()
        try await wait(for: "ready")
    }

    func tell(_ line: String) { running.input.write(Data((line + "\n").utf8)) }

    func wait(for line: String) async throws {
        for _ in 0..<400 { if lines.contains(line) { return }; try await Task.sleep(for: .milliseconds(25)) }
        throw StageFailure(description: "the stage never said \"\(line)\", only \(lines.suffix(5))")
    }

    func stop() {
        guard running.process.isRunning else { return }
        kill(processID, SIGKILL)
        for _ in 0..<200 where running.process.isRunning { usleep(5_000) }
    }
    deinit { stop() }
}

struct StageFailure: Error, CustomStringConvertible { let description: String }

extension Live {
    @Suite struct StageTests {
        @Test func theStageShowsAndSwitches() async throws {
            let stage = try await StageApp("working")
            defer { stage.stop() }
            stage.tell("no such state")
            try await stage.wait(for: "unknown: no such state")
        }
    }
}
