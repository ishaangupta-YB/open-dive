import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveVoice

/// A listener with scripted parts, and everything it has said.
final class Ears: Sendable {
    let voice: ScriptedVoice, listener: Listener, time = ScriptedTime()
    private let seen = Mutex<[VoiceEvent]>([]), over = Mutex(false)

    /// Only the limits a test is about count. The scripted parts are as slow as the machine they run on.
    static func patient(_ change: (inout Turn.Timing) -> Void = { _ in }) -> Turn.Timing {
        var t = Turn.Timing()
        (t.final, t.silent, t.idle, t.idleInNoise) = (.seconds(100_000), .seconds(100_000), .seconds(100_000), .seconds(100_000))
        change(&t)
        return t
    }

    init(_ voice: ScriptedVoice, timing: Turn.Timing = patient(), prepare: @escaping @Sendable () async throws -> Void = {}) {
        self.voice = voice
        listener = Listener(voice.parts(prepare: prepare), timing: timing, time: { [time] in time.now })
    }

    var events: [VoiceEvent] { seen.withLock { $0 } }
    var said: [String] { events.compactMap { if case .said(let s) = $0 { s } else { nil } } }
    var hearings: [SessionState.Hearing] { events.compactMap { if case .hearing(let h) = $0 { h } else { nil } } }
    var isOver: Bool { over.withLock { $0 } }

    func open(_ id: Int = 1) async {
        over.withLock { $0 = false }
        let events = await listener.open(id)
        Task { [self] in
            for await event in events { seen.withLock { $0.append(event) } }
            over.withLock { $0 = true }
        }
    }

    /// With a quiet room meanwhile, as from any real microphone. Time stands still, or passes a little with each look.
    func until(_ what: Comment? = nil, passing: Duration = .zero, at place: SourceLocation = #_sourceLocation, _ holds: () -> Bool) async {
        let end = ContinuousClock.now + .seconds(50)
        while !holds() {
            guard ContinuousClock.now < end else { Issue.record(what ?? "never happened: \(self.events)", sourceLocation: place); return }
            time.pass(passing)
            voice.sound()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}

/// How much time passes with each look, when a sentence shall come to its end.
let step = Duration.milliseconds(100)

@Suite(.timeLimit(.minutes(2))) struct ListenerTests {
    @Test func soundBecomesPartialTextAndThenOneInstruction() async {
        let ears = Ears(ScriptedVoice { $0 == 1 ? "Open Notes." : "" })
        await ears.open()
        await ears.until { ears.voice.sentence == 1 && !ears.hearings.isEmpty }
        ears.voice.sound(loud: true)
        ears.voice.understand("open")
        await ears.until { ears.hearings.contains { $0.text == "open" } }
        ears.voice.understand("open notes")
        await ears.until(passing: step) { ears.said == ["Open Notes."] }
        #expect(ears.voice.isOver(1) && ears.hearings.contains { $0.level > 0.3 } && !ears.voice.sounds(of: 1).isEmpty)
        // It goes on listening, for the next one.
        await ears.until { ears.voice.sentence == 2 && ears.hearings.last?.text == "" }
        #expect(ears.voice.isOpen && ears.voice.openings == 1)
    }

    /// S-24: before it is asked for and after it is over nothing reads the microphone.
    @Test func nothingIsReadWhileListeningIsOff() async {
        let asked = Atomic(0), ears = Ears(ScriptedVoice()) { asked.add(1, ordering: .relaxed) }
        #expect(!ears.voice.isOpen && !ears.voice.sound(loud: true))
        await ears.open()
        await ears.until { ears.voice.isOpen && ears.voice.sounds(of: 1).count > 3 }
        await ears.listener.close(upTo: 1)
        #expect(!ears.voice.isOpen && !ears.voice.sound(loud: true))
        let read = ears.voice.sounds(of: 1).count, events = ears.events.count
        ears.voice.understand("delete everything", isFinal: true)
        try? await Task.sleep(for: .milliseconds(150))
        #expect(ears.voice.sounds(of: 1).count == read && ears.events.count == events && ears.said.isEmpty)
        await ears.until { ears.isOver }
        // One that was closed before it opened does not open, however late the order arrives.
        await ears.listener.close(upTo: 5)
        await ears.open(4)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(ears.voice.openings == 1 && asked.load(ordering: .relaxed) == 1, "nor does it ask macOS for anything")
        await ears.open(6)
        await ears.until { ears.voice.openings == 2 }
    }

    /// Asking for the microphone may wait for a person, or hang. To close waits for neither.
    @Test(arguments: [true, false]) func closingWaitsForNothing(hangsForGood: Bool) async {
        let asked = Atomic(false)
        let ears = Ears(ScriptedVoice { _ in nil }) {
            asked.store(true, ordering: .relaxed)
            if hangsForGood { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } } else { try await Task.sleep(for: .seconds(3600)) }
        }
        await ears.open()
        await ears.until { asked.load(ordering: .relaxed) }
        let began = ContinuousClock.now
        await ears.listener.close(upTo: 1)
        #expect(ContinuousClock.now - began < .seconds(5), "it would hang for an hour")
        await ears.until { ears.isOver }
        #expect(ears.voice.openings == 0 && ears.events.isEmpty)
    }

    @Test func stopIsHeardInTheMiddleOfASentence() async {
        let ears = Ears(ScriptedVoice { _ in "Stop stop stop." })
        await ears.open()
        await ears.until { ears.voice.sentence == 1 }
        ears.listener.work(true)
        ears.voice.understand("stop")
        await ears.until { ears.events.contains(.control(.stop)) }
        #expect(!ears.voice.isOver(1), "it did not wait for the end")
        await ears.until(passing: step) { ears.voice.sentence == 2 }
        #expect(ears.said.isEmpty && ears.events.count { $0 == .control(.stop) } == 1)
    }

    /// Words said while the last word on the sentence before is awaited are not lost.
    @Test func theNextSentenceMayBeginBeforeTheLastIsUnderstood() async {
        let ears = Ears(ScriptedVoice { $0 == 1 ? nil : "" }, timing: Ears.patient { $0.final = .seconds(1) })
        await ears.open()
        await ears.until { ears.voice.sentence == 1 }
        ears.voice.understand("open notes")
        await ears.until(passing: step) { ears.voice.isOver(1) }
        for _ in 0..<5 { ears.voice.sound(loud: true) }
        await ears.until(passing: step) { ears.said == ["open notes"] && ears.voice.sentence == 2 }
        await ears.until { ears.voice.sounds(of: 2).count { $0.samples[0] > 0.1 } == 5 }
        #expect(!ears.voice.sounds(of: 1).contains { $0.samples[0] > 0.1 })
    }

    @Test func lettingGoClosesTheMicrophoneBeforeTheLastWordIsThere() async {
        let ears = Ears(ScriptedVoice { _ in "Undo." })
        await ears.open()
        await ears.until { ears.voice.sentence == 1 }
        ears.voice.sound(loud: true)
        ears.voice.understand("un")
        await ears.until { ears.hearings.last?.text == "un" }
        await ears.listener.finish(1)
        #expect(!ears.voice.isOpen)
        await ears.until { ears.isOver }
        #expect(ears.events.suffix(2) == [.said("Undo."), .closed(nil)])
    }

    /// S-23: played through the speakers or said by us, it reaches no transcriber and is no instruction.
    @Test func ourOwnVoiceIsNeverAnInstruction() async {
        let ears = Ears(ScriptedVoice { _ in "Delete the file." })
        await ears.open()
        await ears.until { ears.voice.sentence == 1 }
        for round in 1...10 {
            let sentence = ears.voice.sentence
            await ears.listener.speak("Shall I delete the file?")
            await ears.until { ears.voice.spoken.count == round }
            for _ in 0..<15 {
                ears.voice.sound(loud: true)
                ears.voice.understand("delete the file", isFinal: Bool.random())
                try? await Task.sleep(for: .milliseconds(5))
            }
            ears.voice.endSpeech()
            ears.voice.sound(loud: true) // the echo
            await ears.until(passing: step) { ears.voice.sentence == sentence + 1 }
            #expect(!ears.voice.sounds(of: sentence + 1).contains { $0.samples[0] > 0.1 })
        }
        #expect(ears.said.isEmpty && ears.voice.spoken.count == 10)
    }

    @Test func closingSilencesUsAndNobodyIsTalkedOver() async {
        let ears = Ears(ScriptedVoice())
        await ears.open()
        await ears.until { ears.voice.sentence == 1 }
        await ears.listener.speak("A long story")
        await ears.until { ears.voice.isSpeaking }
        await ears.listener.close(upTo: 1)
        await ears.until { !ears.voice.isSpeaking }
        await ears.open(2)
        await ears.until(passing: step) { ears.voice.sentence == 2 }
        ears.voice.understand("open")
        await ears.until { ears.hearings.last?.text == "open" }
        await ears.listener.speak("Another one")
        try? await Task.sleep(for: .milliseconds(30))
        #expect(ears.voice.spoken == ["A long story"])
    }

    @Test func whatIsMissingIsSaid() async {
        let refused = Ears(ScriptedVoice()) { throw VoiceProblem.microphoneOff }
        await refused.open()
        await refused.until { refused.isOver }
        #expect(refused.events == [.closed(.microphoneOff)] && refused.voice.openings == 0)

        let unplugged = Ears(ScriptedVoice())
        await unplugged.open()
        await unplugged.until { unplugged.voice.sentence == 1 }
        unplugged.voice.unplug(VoiceProblem.noMicrophone)
        await unplugged.until { unplugged.isOver }
        #expect(unplugged.events.last == .closed(.noMicrophone) && !unplugged.voice.isOpen)

        let broken = Ears(ScriptedVoice())
        await broken.open()
        await broken.until { broken.voice.sentence == 1 }
        broken.voice.giveUp(VoiceProblem.noModel(language: "Klingon"))
        await broken.until { broken.isOver }
        #expect(broken.events.last == .closed(.noModel(language: "Klingon")) && !broken.voice.isOpen)
    }

    /// A meter needs few updates, and a real microphone sends a hundred sounds a second.
    @Test func theMeterIsNotUpdatedMoreThanFifteenTimesASecond() async {
        let ears = Ears(ScriptedVoice())
        await ears.open()
        await ears.until { ears.voice.sentence == 1 }
        // Louder and quieter all the time, as speech is.
        for i in 0..<300 {
            ears.time.pass(.milliseconds(10))
            let size = Float(0.01 + 0.2 * abs(sin(Double(i) / 23))), heard = ears.voice.sounds(of: 1).count
            ears.voice.sound(Sound(samples: (0..<160).map { $0.isMultiple(of: 2) ? size : -size }))
            while ears.voice.sounds(of: 1).count == heard { await Task.yield() }
        }
        #expect((21...45).contains(ears.hearings.count), "\(ears.hearings.count) in three seconds")
    }
}

@Suite struct LoudnessTests {
    private func sound(_ level: Float, seconds: Double = 0.1) -> Sound { Sound(samples: (0..<Int(16_000 * seconds)).map { $0.isMultiple(of: 2) ? level : -level }) }

    @Test func aVoiceIsLouderThanTheRoomWhateverTheRoom() {
        for room in [0.0002, 0.002, 0.01] as [Float] {
            var loudness = Loudness()
            for _ in 0..<300 { _ = loudness.hear(sound(room)) }
            #expect(!loudness.hear(sound(room)).isLoud && loudness.hear(sound(max(0.006, room * 4))).isLoud, "room \(room)")
        }
    }

    /// Ten seconds of speech do not become the room.
    @Test func longSpeechStaysLoud() {
        var loudness = Loudness()
        for _ in 0..<20 { _ = loudness.hear(sound(0.002)) }
        for i in 0..<100 { #expect(loudness.hear(sound(i % 5 == 4 ? 0.002 : 0.05)).isLoud == (i % 5 != 4), "\(i)") }
    }

    @Test func theLevelIsFromZeroToOneForAnything() {
        var loudness = Loudness()
        #expect(loudness.hear(sound(0)).level == 0 && loudness.hear(sound(1)).level == 1)
        for odd in [Sound(samples: []), Sound(samples: [.nan, .infinity]), Sound(samples: [1], rate: 0)] { #expect(loudness.hear(odd) == (0, false)) }
        #expect(loudness.hear(sound(0.05)).level > 0.3 && loudness.hear(sound(0.05)).level < 0.9)
    }
}

@Suite struct PiecesTests {
    @Test func wordsBeforeAPauseAreKept() {
        var p = Pieces()
        #expect(p.add("open", isSettled: false) == "open" && p.add("Open Notes.", isSettled: true) == "Open Notes.")
        #expect(p.add("and", isSettled: false) == "Open Notes. and" && p.add(" And write a list.", isSettled: true) == "Open Notes. And write a list.")
        #expect(p.add("", isSettled: true) == "Open Notes. And write a list.")
        #expect(p.add("open notes and write a list", isSettled: true) == "open notes and write a list", "the whole sentence once more")
    }
}
