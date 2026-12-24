import AppKit
import OpenDiveCore
import OpenDiveMac
import OpenDiveTestKit
import Synchronization
import Testing

/// Parent of every test that drives the real desktop. Serialized as a whole, because there is one mouse:
///   extension Live { @Suite struct MyTests { ... } }
/// Takes over the machine, so it only runs in CI or when asked for:
///   OPENDIVE_LIVE_DESKTOP=1 swift test --filter OpenDiveMacTests
@Suite(.serialized, .timeLimit(.minutes(5)), .enabled(if: ProcessInfo.processInfo.environment["OPENDIVE_LIVE_DESKTOP"] != nil))
enum Live {}

/// Runs one scene of `Fixtures/Mac` in its own process and collects what it logs.
final class FixtureApp: Sendable {
    /// `Process` is only started, asked for its state and terminated here, which is safe from any thread.
    private struct Running: @unchecked Sendable { let process: Process }
    private struct State { var running: Running?; var log = "" }
    private let state = Mutex(State())
    static let executable = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../.build/debug/OpenDiveFixture").standardizedFileURL

    /// Lines the scene printed, oldest first.
    var log: [String] { state.withLock { $0.log.split(separator: "\n").map(String.init) } }
    var processID: pid_t { state.withLock { $0.running?.process.processIdentifier ?? 0 } }

    /// Starts the scene afresh and returns once it is in front and `desktop` can see its window.
    func start(_ scene: String, _ arguments: [String] = [], in desktop: MacDesktop) async throws {
        stop()
        state.withLock { $0.log = "" }
        let process = Process(), pipe = Pipe()
        process.executableURL = Self.executable
        process.arguments = [scene] + arguments
        process.standardOutput = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let text = String(decoding: h.availableData, as: UTF8.self)
            guard let self, !text.isEmpty else { h.readabilityHandler = nil; return }
            append(text)
        }
        try process.run()
        let pid = process.processIdentifier
        let running = Running(process: process)
        state.withLock { $0.running = running }
        for _ in 0..<200 {
            if let s = try? await desktop.observe(.elements), s.app.processID == pid, !s.elements.isEmpty { return }
            NSRunningApplication(processIdentifier: pid)?.activate()
            try await Task.sleep(for: .milliseconds(25))
        }
        throw ConformanceFailure("scene \(scene) never came to the front")
    }

    private func append(_ text: String) { state.withLock { $0.log += text } }

    func stop() {
        let old: Running? = state.withLock { s in
            let running = s.running
            s.running = nil
            return running
        }
        guard let old, old.process.isRunning else { return }
        // Not waitUntilExit: away from the main run loop it can miss the exit and wait forever.
        kill(old.process.processIdentifier, SIGKILL)
        for _ in 0..<200 where old.process.isRunning { usleep(5_000) }
    }
}
