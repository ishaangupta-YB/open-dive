@preconcurrency import AVFoundation
import Foundation
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import OpenDiveSession
import OpenDiveTestKit
import OpenDiveVoice
import Synchronization
import Testing
@testable import OpenDiveApp

/// The gate of phase 3: from the end of speech to the first thing that happens on the desktop, at most 700 ms at the median. The
/// whole session behind the real microphone code, on a Mac that hears what it plays (`scripts/mac.py <id> hear VoiceGate`). The
/// desktop is a pretended one that notes the time, so that opening an app does not count, and no model is asked.
@Suite(.serialized, .timeLimit(.minutes(5)), .enabled(if: ProcessInfo.processInfo.environment["OPENDIVE_LOOPBACK"] != nil)) struct VoiceGateTests {
    final class NobodyThere: PersonWatcher {
        let works = Mutex(false)
        func start(onSignal: @escaping @Sendable (TakeoverDetector.Signal) -> Void) -> Bool { works.withLock { $0 = true }; return true }
        func stop() { works.withLock { $0 = false } }
        func begin() {}
        func mayResume(after tier: RiskTier, sameApp: Bool) -> Bool { false }
        var isWatching: Bool { works.withLock { $0 } }
    }

    final class Bench: Sendable {
        let desk = FakeDesktop(), session: LiveSession, voice: MacVoice, last = Mutex(SessionState())
        init(_ change: (inout Preferences) -> Void = { _ in }) async throws {
            var p = Preferences()
            (p.consent, p.voiceConsent) = (.init(provider: "openrouter"), Date())
            change(&p)
            let key = ProcessInfo.processInfo.environment["VERCEL_API_KEY"]
            voice = MacVoice(name: "Vercel AI Gateway", cloud: { [p] in CloudChoice(p, key: key) })
            var parts = voice.parts
            // The pause has to be heard: without a key the app would take our own sound out of it.
            parts.source = Microphone(cancelsEcho: false)
            let folder = FileManager.default.temporaryDirectory.appending(path: "gate-\(UUID().uuidString)")
            session = LiveSession(SessionParts(driver: desk, watcher: NobodyThere(), keys: KeyStore(), preferences: { [p] in p }, model: { _, _, _ in ScriptedModel(Array(repeating: { _ in [.finished(summary: "done")] }, count: 50)) }, folder: folder, voice: parts))
            Task { [weak self, session] in for await s in await session.states() { self?.last.withLock { $0 = s } } }
            try await parts.prepare()
            await parts.warmUp()
        }
        func until(_ holds: (SessionState) -> Bool) async throws {
            let end = ContinuousClock.now + .seconds(20)
            while !holds(last.withLock { $0 }) { guard .now < end else { throw StageFailure(description: "never happened: \(last.withLock { $0 })") }; try await Task.sleep(for: .milliseconds(2)) }
        }
        func count() async -> Int { await desk.performed.count { $0 == .openApp("Notes") } }
    }

    static func file(_ text: String) throws -> AVAudioPlayer {
        let url = FileManager.default.temporaryDirectory.appending(path: "gate-\(UUID().uuidString).aiff"), say = Process()
        (say.executableURL, say.arguments) = (URL(filePath: "/usr/bin/say"), ["-v", "Samantha", "-o", url.path, text])
        try say.run()
        say.waitUntilExit()
        let player = try AVAudioPlayer(contentsOf: url)
        player.prepareToPlay()
        return player
    }

    /// Milliseconds from the last sound to the app being opened. Below zero: before they had finished.
    static func times(_ text: String, _ rounds: Int, held: Bool, on bench: Bench, pause: Duration = .zero) async throws -> [Double] {
        var all: [Double] = []
        let player = try file(text)
        for _ in 0..<rounds {
            let before = await bench.count()
            await bench.session.send(.talk)
            if !held { await bench.session.send(.letGoOfKey) }
            try await bench.until { $0.hearing != nil }
            let watch = Task { () -> ContinuousClock.Instant? in
                for _ in 0..<10_000 { if await bench.count() > before { return .now }; try? await Task.sleep(for: .milliseconds(1)) }
                return nil
            }
            player.play()
            while player.isPlaying { try await Task.sleep(for: .milliseconds(1)) }
            let ended = ContinuousClock.now
            if held { await bench.session.send(.finishSpeaking) }
            let acted = try #require(await watch.value, "\(bench.last.withLock { $0 })")
            all.append(((acted - ended) / .milliseconds(1)).rounded())
            try await bench.until { !$0.hasTask && $0.ending != nil && $0.input == .typing }
            await bench.session.send(.dismiss)
            try await Task.sleep(for: pause)
        }
        return all.sorted()
    }
    static func line(_ name: String, _ t: [Double]) -> String { "METRIC gate \(name): p50=\(t[t.count / 2]) worst=\(t.last!) best=\(t[0]) n=\(t.count)" }

    @Test func fromTheEndOfSpeechToTheFirstAction() async throws {
        let bench = try await Bench()
        let held = try await Self.times("Open Notes.", 12, held: true, on: bench), long = try await Self.times("Open Notes and write a shopping list.", 12, held: true, on: bench)
        let tapped = try await Self.times("Open Notes.", 6, held: false, on: bench)
        print(Self.line("key, \"open notes\"", held)); print(Self.line("key, \"open notes and write a list\"", long)); print(Self.line("tap, \"open notes\"", tapped))
        #expect(held[held.count / 2] <= 700)
        #expect(long[long.count / 2] < 0, "before they have finished")
    }

    /// The same with a service that has the last word. Five sentences a minute are free.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["VERCEL_API_KEY"] != nil)) func withAServiceToo() async throws {
        for (name, hears, talks) in [("a service", Gateway.hears as String?, nil as String?), ("a conversation", nil, Gateway.talks)] {
            let bench = try await Bench { $0.cloudVoice = .init(provider: Gateway.provider, hears: hears, talks: talks) }
            let t = try await Self.times("Open Notes.", 5, held: true, on: bench, pause: .seconds(1))
            print(Self.line("key, \(name)", t) + " problem=\(bench.voice.problem ?? "none")")
            #expect(bench.voice.problem == nil && t[t.count / 2] <= 1_500)
        }
    }
}
