@preconcurrency import AVFoundation
import Foundation
import OpenDiveCore
import OpenDiveVoice
import Synchronization
import Testing
@testable import OpenDiveMac

/// The real microphone code, on a Mac whose sound device plays into its own microphone (`scripts/mac.py <id> ears`). What the Mac
/// plays arrives without any loss: a perfect voice, and the worst echo there can be. It is no room: no noise, no distance.
@Suite(.serialized, .timeLimit(.minutes(5)), .enabled(if: ProcessInfo.processInfo.environment["OPENDIVE_LOOPBACK"] != nil)) struct LoopbackTests {
    static let commands = [
        "Open Notes and write a shopping list.", "Reply to Tom that Tuesday works.", "Scroll down.", "Close this window.", "Find the invoice from March.",
        "Rename the folder to Holiday pictures.", "Turn on dark mode.", "Search for flights to Lisbon.", "Copy the second paragraph.", "Undo that.",
        "Create a new calendar event for Friday at noon.", "Open the downloads folder.", "Tell Ann that I will be late.", "Make the text bigger.", "Play the next song.",
        "Delete the first line.", "Go back to the previous page.", "Sort the list by date.", "What is on my screen?", "Move the file to the desktop.",
    ]

    /// Everything a listener says, and when.
    final class Log: Sendable {
        private let all = Mutex<[(at: ContinuousClock.Instant, event: VoiceEvent)]>([])
        var events: [VoiceEvent] { all.withLock { $0.map(\.event) } }
        var said: [String] { events.compactMap { if case .said(let s) = $0 { s } else { nil } } }
        func follow(_ events: AsyncStream<VoiceEvent>) { Task { for await e in events { all.withLock { $0.append((.now, e)) } } } }
        func first(_ holds: (VoiceEvent) -> Bool) -> ContinuousClock.Instant? { all.withLock { $0.first { holds($0.event) }?.at } }
        func wait(_ seconds: Double = 20, _ holds: (VoiceEvent) -> Bool) async -> ContinuousClock.Instant? {
            let end = ContinuousClock.now + .seconds(seconds)
            while ContinuousClock.now < end { if let at = first(holds) { return at }; try? await Task.sleep(for: .milliseconds(2)) }
            return nil
        }
    }

    /// Sound from the loudspeaker. Ends on time, which `afplay` does not.
    static func file(_ text: String, voice: String = "Samantha") throws -> AVAudioPlayer {
        let url = FileManager.default.temporaryDirectory.appending(path: "loop-\(UUID().uuidString).aiff"), say = Process()
        say.executableURL = URL(filePath: "/usr/bin/say")
        say.arguments = ["-v", voice, "-o", url.path, text]
        try say.run()
        say.waitUntilExit()
        let player = try AVAudioPlayer(contentsOf: url)
        player.prepareToPlay()
        return player
    }

    static func isHearing(_ e: VoiceEvent) -> Bool { if case .hearing = e { true } else { false } }
    static func isClosed(_ e: VoiceEvent) -> Bool { if case .closed = e { true } else { false } }
    static func isSaid(_ e: VoiceEvent) -> Bool { if case .said = e { true } else { false } }
    static func ms(_ d: Duration) -> Double { (d / .milliseconds(1) * 10).rounded() / 10 }
    static func percentile(_ v: [Double], _ p: Double) -> Double { let s = v.sorted(); return s.isEmpty ? .nan : s[min(s.count - 1, Int(Double(s.count) * p))] }

    /// F-45 and the gate: from the key coming up to an instruction.
    @Test func aHeldKeyFromTheMicrophoneToTheInstruction() async throws {
        let parts = VoiceParts.mac()
        try await parts.prepare()
        await parts.warmUp()
        let listener = Listener(parts)
        var opened: [Double] = [], waits: [Double] = [], wrong: [String] = []
        for (n, text) in Self.commands.enumerated() {
            let log = Log(), player = try Self.file(text), pressed = ContinuousClock.now
            log.follow(await listener.open(n + 1, .held))
            let hears = try #require(await log.wait(20, Self.isHearing), "\(log.events)")
            opened.append(Self.ms(hears - pressed))
            player.play()
            // Lets go with the last sound of the file, as people do.
            while player.isPlaying { try await Task.sleep(for: .milliseconds(2)) }
            let released = ContinuousClock.now
            await listener.finish(n + 1)
            let said = await log.wait(20) { Self.isSaid($0) || Self.isClosed($0) }
            waits.append(said.map { Self.ms($0 - released) } ?? .nan)
            _ = await log.wait(20, Self.isClosed)
            let closed = log.first { if case .understanding = $0 { true } else { false } }
            print("METRIC loop_sentence closed_ms=\(closed.map { Self.ms($0 - released) } ?? .nan) said_ms=\(waits.last!) partial=\(log.events.compactMap { if case .understanding(let t) = $0 { t } else { nil } }.last ?? "-") final=\(log.said)")
            if VoiceTests.words(log.said.first ?? "") != VoiceTests.words(text) { wrong.append("\(text) -> \(log.said)") }
            #expect(log.said.count <= 1)
        }
        print("METRIC loop_key_to_open_ms p50=\(Self.percentile(opened, 0.5)) max=\(opened.max() ?? 0) n=\(opened.count)")
        print("METRIC loop_release_to_instruction_ms p50=\(Self.percentile(waits, 0.5)) p95=\(Self.percentile(waits, 0.95)) max=\(waits.max() ?? 0) n=\(waits.count)")
        print("METRIC loop_sentences_right=\(Self.commands.count - wrong.count) of \(Self.commands.count): \(wrong)")
        #expect(wrong.count <= 2)
        #expect(Self.percentile(waits, 0.5) < 700)
    }
}
