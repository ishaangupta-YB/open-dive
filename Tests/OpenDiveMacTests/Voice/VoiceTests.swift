@preconcurrency import AVFoundation
import Foundation
import OpenDiveCore
import OpenDiveTestKit
import OpenDiveVoice
import Synchronization
import Testing
@testable import OpenDiveMac

/// Real engines on real speech. The rented Mac has no microphone, so macOS reads a sentence into a file, and the file
/// takes the microphone's place.
@Suite(.serialized, .timeLimit(.minutes(5)), .enabled(if: ProcessInfo.processInfo.environment["OPENDIVE_LIVE_DESKTOP"] != nil)) struct VoiceTests {
    static let ready = Task { let t = AppleTranscriber(language: Locale(identifier: "en-US")); try await t.prepare(); return t }

    /// What the voice of macOS says, in pieces of 20 ms as a microphone gives them.
    static func speech(_ text: String) throws -> [Sound] {
        let file = FileManager.default.temporaryDirectory.appending(path: "speech-\(UUID().uuidString).aiff")
        defer { try? FileManager.default.removeItem(at: file) }
        let say = Process()
        say.executableURL = URL(filePath: "/usr/bin/say")
        say.arguments = ["-v", "Samantha", "-o", file.path, text]
        try say.run()
        say.waitUntilExit()
        let audio = try AVAudioFile(forReading: file), rate = audio.processingFormat.sampleRate
        var all: [Sound] = []
        while audio.framePosition < audio.length {
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(rate / 50)))
            try audio.read(into: buffer)
            all.append(try #require(Sound(buffer)))
        }
        return all
    }

    static func words(_ s: String) -> [String] { s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    @Test func aRecordedSentenceBecomesPartialsAndAFinal() async throws {
        let began = ContinuousClock.now, transcriber = try await Self.ready.value, cold = ContinuousClock.now - began
        try await transcriber.prepare()
        print("METRIC voice engine: \(transcriber.engine!), ready after \(cold), and again after \(ContinuousClock.now - began - cold)")
        for text in ["Open Notes and write a shopping list.", "Reply to Tom that Tuesday works."] {
            let sounds = try Self.speech(text), ended = Shared(ContinuousClock.now)
            let (stream, feed) = AsyncStream.makeStream(of: Sound.self)
            Task {
                // As fast as it is spoken, with half a second of quiet after it.
                for sound in sounds + Array(repeating: Sound(samples: Array(repeating: 0, count: 320)), count: 25) { feed.yield(sound); try? await Task.sleep(for: .milliseconds(18)) }
                ended.withLock { $0 = .now }
                feed.finish()
            }
            var partials: [String] = [], last: Transcript?
            for try await t in transcriber.transcribe(stream) { if t.isFinal { last = t } else { partials.append(t.text) } }
            print("METRIC voice: \"\(last?.text ?? "nothing")\" after \(partials.count) partials, last word \(ContinuousClock.now - ended.withLock { $0 }) after the end")
            #expect(Self.words(last?.text ?? "") == Self.words(text))
            #expect(partials.count > 1, "\(partials)")
        }
    }

    @Test func silenceIsAnEmptySentenceAndGivingUpWaitsForNothing() async throws {
        let transcriber = try await Self.ready.value
        let (silence, feed) = AsyncStream.makeStream(of: Sound.self)
        for _ in 0..<50 { feed.yield(Sound(samples: Array(repeating: 0, count: 320))) }
        feed.finish()
        var said = ""
        for try await t in transcriber.transcribe(silence) { said = t.text }
        #expect(said.isEmpty)
        // A sentence without an end, given up.
        let (open, more) = AsyncStream.makeStream(of: Sound.self)
        for sound in try Self.speech("Delete the file") { more.yield(sound) }
        let reader = Task { for try await _ in transcriber.transcribe(open) {} }
        try await Task.sleep(for: .milliseconds(500))
        let began = ContinuousClock.now
        reader.cancel()
        _ = await reader.result
        #expect(ContinuousClock.now - began < .milliseconds(200))
    }

    final class Shared<Value: Sendable>: Sendable {
        private let value: Mutex<Value>
        init(_ value: Value) { self.value = Mutex(value) }
        func withLock<R: Sendable>(_ body: (inout Value) -> R) -> R { value.withLock { v in body(&v) } }
    }

    /// Plays into the scripted microphone, at the speed of speech, and a quiet room in between.
    final class Player: Sendable {
        private let left = Mutex<[Sound]>([]), running = Mutex<Task<Void, Never>?>(nil)
        var isDone: Bool { left.withLock { $0.isEmpty } }
        func play(_ sounds: [Sound]) { left.withLock { $0 = sounds } }
        private func next() -> Sound { left.withLock { $0.isEmpty ? nil : $0.removeFirst() } ?? Sound(samples: (0..<320).map { _ in Float.random(in: -0.0005...0.0005) }) }
        func start(into microphone: ScriptedVoice) {
            running.withLock { $0 = Task { while !Task.isCancelled { microphone.sound(self.next()); try? await Task.sleep(for: .milliseconds(19)) } } }
        }
        func stop() { running.withLock { $0?.cancel() } }
    }

    /// The whole of listening: quiet, a sentence, quiet, with nobody saying when it ends. And "stop" while a task runs.
    @Test func theListenerHearsARecordingLikeAPerson() async throws {
        let transcriber = try await Self.ready.value, microphone = ScriptedVoice()
        let listener = Listener(VoiceParts(source: microphone, transcriber: transcriber, speaker: microphone))
        let events = await listener.open(1), seen = Shared<[VoiceEvent]>([]), player = Player()
        let reader = Task { for await event in events { seen.withLock { $0.append(event) } } }
        player.start(into: microphone)
        defer { reader.cancel(); player.stop() }
        func until(_ holds: ([VoiceEvent]) -> Bool) async -> Duration? {
            let began = ContinuousClock.now
            while !holds(seen.withLock { $0 }) {
                if ContinuousClock.now - began > .seconds(20) { Issue.record("never happened: \(seen.withLock { $0.filter { if case .hearing(let h) = $0 { !h.text.isEmpty } else { true } } })"); return nil }
                try? await Task.sleep(for: .milliseconds(5))
            }
            return ContinuousClock.now - began
        }
        let sentence = try Self.speech("Open Notes and write a shopping list.")
        player.play(sentence)
        _ = await until { _ in player.isDone }
        let time = await until { $0.contains { if case .said = $0 { true } else { false } } }
        let said = seen.withLock { $0.compactMap { if case .said(let s) = $0 { s } else { nil } } }
        print("METRIC voice: instruction \(time.map { "\($0)" } ?? "never") after the last sound: \(said)")
        #expect(said.map(Self.words) == [["open", "notes", "and", "write", "a", "shopping", "list"]])

        listener.work(true)
        let stop = try Self.speech("Stop!")
        player.play(stop)
        _ = await until { _ in player.isDone }
        let stopped = await until { $0.contains(.control(.stop)) }
        print("METRIC voice: stop \(stopped.map { "\($0)" } ?? "never") after the last sound")
        await listener.close(upTo: 1)
        #expect(!microphone.isOpen)
    }

    @Test func aMacWithoutAMicrophoneSaysSo() async throws {
        guard AVCaptureDevice.default(for: .audio) == nil else { return }
        await #expect(throws: VoiceProblem.noMicrophone) { try await MacVoice().parts.prepare() }
        await #expect(throws: VoiceProblem.noMicrophone) { for try await _ in Microphone().listen(.held) {} }
    }

    @Test func speakingEndsAndIsCutOffAtOnce() async throws {
        let speaker = SystemSpeaker()
        let long = Task { await speaker.speak(String(repeating: "This goes on and on. ", count: 60)) }
        try await Task.sleep(for: .seconds(1))
        let began = ContinuousClock.now
        long.cancel()
        await long.value
        #expect(ContinuousClock.now - began < .milliseconds(100))
        let never = Task { try? await Task.sleep(for: .seconds(60)); await speaker.speak("Never said") }
        never.cancel()
        await never.value
    }

    @Test func soundKeepsItsLengthAndPitchWhenItIsConverted() throws {
        let format = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true))
        let converter = SoundConverter(to: format)
        var frames = 0, crossings = 0, last: Int16 = 0
        for piece in 0..<100 {
            let sound = Sound(samples: (0..<960).map { sin(Float(piece * 960 + $0) * 2 * .pi * 440 / 48_000) * 0.5 }, rate: 48_000)
            guard let out = converter.convert(sound) else { continue }
            frames += Int(out.frameLength)
            for i in 0..<Int(out.frameLength) { let s = out.int16ChannelData![0][i]; if last < 0, s >= 0 { crossings += 1 }; last = s }
        }
        #expect(abs(frames - 32_000) < 400 && abs(crossings - 880) < 12, "\(frames) frames, \(crossings) waves")
    }
}
