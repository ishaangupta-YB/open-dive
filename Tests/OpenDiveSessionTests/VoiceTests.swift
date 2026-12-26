import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import OpenDiveVoice
import Synchronization
import Testing
@testable import OpenDiveSession

/// The whole way from the microphone to the end of a task, with scripted sound, words and model.
@Suite(.timeLimit(.minutes(1))) struct VoiceTests {
    /// A person who has agreed to voice, in a quiet room.
    final class Room: Sendable {
        let voice: ScriptedVoice, bench: Bench
        private let hum: Task<Void, Never>

        init(_ turns: [ScriptedModel.Turn] = [], items: [FakeDesktop.Item] = [], voice: ScriptedVoice = ScriptedVoice { _ in "" }, prepare: @escaping @Sendable () async throws -> Void = {},
             timing: SessionTiming = Bench.quick, change: (inout Preferences) -> Void = { _ in }) {
            self.voice = voice
            bench = Bench(turns, items: items, timing: timing, voice: voice.parts(prepare: prepare)) { $0.voiceConsent = Date(); change(&$0) }
            hum = Task { while !Task.isCancelled { voice.sound(); try? await Task.sleep(for: .milliseconds(5)) } }
        }
        deinit { hum.cancel() }

        var session: LiveSession { bench.session }
        func listen(at place: SourceLocation = #_sourceLocation) async {
            await session.send(.use(.voice))
            await bench.until("it listens", at: place) { $0.hearing != nil }
            await until(at: place) { voice.sentence > 0 }
        }
        /// Says it as a sentence of its own, once the one before is over.
        func say(_ text: String, at place: SourceLocation = #_sourceLocation) async {
            let sentence = voice.sentence
            voice.understand(text)
            await until(at: place) { voice.sentence > sentence }
        }
        func until(at place: SourceLocation = #_sourceLocation, _ holds: () -> Bool) async {
            let end = ContinuousClock.now + .seconds(8)
            while !holds() {
                guard ContinuousClock.now < end else { Issue.record("never happened: \(bench.last)", sourceLocation: place); return }
                try? await Task.sleep(for: .milliseconds(2))
            }
        }
        var tasks: [String] { bench.shelf.states.withLock { states in states.compactMap(\.instruction).reduce(into: []) { if $0.last != $1 { $0.append($1) } } } }
    }

    @Test func aSpokenSentenceIsCarriedOutLikeATypedOne() async {
        let room = Room([finish("Ann knows.")])
        await room.listen()
        #expect(room.bench.last.phase == .listening && room.bench.last.input == .voice)
        room.voice.understand("tell")
        await room.bench.until { $0.hearing?.text == "tell" && $0.phase == .listening }
        #expect(room.tasks.isEmpty, "nothing starts from half a sentence")
        await room.say("tell Ann that Tuesday works")
        let end = await room.bench.until { $0.ending != nil }
        #expect(end.ending == .completed("Ann knows.") && room.tasks == ["tell Ann that Tuesday works"])
        // The result stays on show while it still listens, until the person says something new.
        await room.bench.until { $0.hearing != nil && $0.phase == .idle }
        room.voice.understand("and")
        await room.bench.until { $0.phase == .listening }
        #expect(room.voice.openings == 1)
    }

    @Test func withoutAYesToVoiceTheMicrophoneStaysClosed() async {
        let asked = Atomic(false), room = Room(prepare: { asked.store(true, ordering: .relaxed) }, change: { $0.voiceConsent = nil })
        await room.session.send(.use(.voice))
        #expect(room.bench.last.voiceProblem == .notAgreed && room.bench.last.input == .typing && room.bench.last.phase == .idle)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(room.voice.openings == 0 && !asked.load(ordering: .relaxed))
        #expect(!room.bench.shelf.states.withLock { $0.contains { $0.hearing != nil } })
        // Agreed, and asked for again.
        room.bench.shelf.choices.withLock { $0.voiceConsent = Date() }
        await room.listen()
        #expect(room.bench.last.voiceProblem == nil)
        // And taken back while it is open.
        room.bench.shelf.choices.withLock { $0.voiceConsent = nil }
        await room.bench.until { $0.voiceProblem == .notAgreed && $0.hearing == nil && $0.phase == .idle }
        await room.until { !room.voice.isOpen }
    }

    @Test func aRefusedMicrophoneIsSaidInWords() async {
        let room = Room(prepare: { throw VoiceProblem.microphoneOff })
        await room.session.send(.use(.voice))
        let state = await room.bench.until { $0.voiceProblem != nil }
        #expect(state.voiceProblem == .microphoneOff && state.phase == .idle && state.input == .typing && room.voice.openings == 0)
        #expect(state.voiceProblem!.text.contains("System Settings"))
        let none = Bench { $0.voiceConsent = Date() }
        await none.session.send(.use(.voice))
        #expect(none.last.voiceProblem != nil && none.last.phase == .idle)
    }

    /// Typing, stop and Escape twice: at once, whatever the sound system does, and the sentence is forgotten.
    @Test(arguments: [SessionCommand.use(.typing), .stop]) func itEndsAtOnce(command: SessionCommand) async {
        let room = Room([finish("no")])
        await room.listen()
        room.voice.understand("delete everything")
        await room.bench.until { $0.hearing?.text == "delete everything" }
        await room.session.send(command)
        #expect(room.bench.last.hearing == nil && room.bench.last.phase == .idle && room.bench.last.input == .typing)
        await room.until { !room.voice.isOpen }
        room.voice.understand("delete everything", isFinal: true)
        try? await Task.sleep(for: .milliseconds(250))
        #expect(room.tasks.isEmpty && room.bench.last.hearing == nil)

        // While macOS still asks, and while nobody answers.
        let slow = Room(prepare: { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } })
        await slow.session.send(.use(.voice))
        #expect(slow.bench.last.input == .voice && slow.bench.last.hearing == nil && slow.bench.last.phase == .idle)
        let began = ContinuousClock.now
        await slow.session.send(command)
        #expect(ContinuousClock.now - began < .milliseconds(200) && slow.bench.last.input == .typing)
    }

    /// A stop takes back what was said before it and has not begun, by voice or by hand.
    @Test(arguments: [true, false]) func aStopTakesBackASentenceThatWaits(isSpoken: Bool) async {
        let room = Room([{ _ in try await hang() }, { _ in try await hang() }, finish("no")])
        await room.listen()
        await room.say("sort my files")
        await room.bench.until { $0.sendingTo != nil }
        await room.session.send(.pause)
        room.bench.shelf.reading.withLock { $0 = .milliseconds(800) } // going on asks for the consent again
        await room.say("by date")
        await room.say("and delete everything")
        #expect(room.bench.last.phase == .paused(.asked))
        if isSpoken { room.voice.understand("stop") } else { await room.session.send(.stop) }
        await room.bench.until { $0.ending == .stopped }
        try? await Task.sleep(for: .milliseconds(1_000))
        #expect(!room.bench.last.hasTask && !room.tasks.contains("and delete everything"))
    }

    /// Nothing that was on its way makes it look as if it still listened, or did not.
    @Test func whatWasOnItsWayWhenItClosedIsNotShown() async {
        let room = Room()
        for round in 0..<40 {
            await room.listen()
            for n in 0..<20 { room.voice.understand("\(round) \(n)") }
            if round.isMultiple(of: 2) { await Task.yield() }
            await room.session.send(.use(.typing))
            #expect(room.bench.last.hearing == nil)
            for _ in 0..<10 { await Task.yield() }
            #expect(room.bench.last.hearing == nil && room.bench.last.phase == .idle, "round \(round)")
        }
    }

    @Test func aSpokenStopEndsTheTaskBeforeTheSentenceIsOver() async {
        let room = Room([{ _ in try await hang() }, finish("no")])
        await room.listen()
        await room.say("sort my files")
        await room.bench.until { $0.sendingTo != nil }
        let sentence = room.voice.sentence, began = ContinuousClock.now
        room.voice.understand("stop")
        await room.bench.until { $0.ending == .stopped }
        #expect(ContinuousClock.now - began < .milliseconds(500) && room.voice.sentence == sentence)
        // Nothing of that sentence is a new task, and the microphone is still there for the next one.
        room.voice.understand("stop stop no")
        await room.until { room.voice.sentence > sentence }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(room.tasks == ["sort my files"] && room.bench.last.hearing != nil && !room.bench.last.hasTask)
    }

    @Test func escapeTwiceClosesTheMicrophoneToo() async {
        let room = Room([{ _ in try await hang() }])
        await room.listen()
        await room.say("sort my files")
        await room.bench.until { $0.sendingTo != nil }
        room.bench.watcher.signal(.stop)
        await room.bench.until { $0.ending == .stopped && $0.hearing == nil && $0.input == .typing }
        await room.until { !room.voice.isOpen }
    }

    @Test func waitPausesAndTheRestOfTheSentenceCorrects() async {
        let room = Room([{ _ in try await hang() }, finish("the second one")])
        await room.listen()
        await room.say("open the mail from Ann")
        await room.bench.until { $0.sendingTo != nil }
        room.voice.understand("wait")
        await room.bench.until { $0.phase == .paused(.asked) }
        #expect(room.bench.last.hearing != nil)
        await room.say("wait, the second one")
        let end = await room.bench.until { $0.ending != nil }
        #expect(end.ending == .completed("the second one") && room.tasks == ["open the mail from Ann", "wait, the second one"])
    }

    /// ADR-0006: what is heard may come from anybody in the room. It never answers yes, and may answer no.
    @Test func aSpokenYesApprovesNothing() async {
        let room = Room([SteeringTests.send, finish("not sent")], items: SteeringTests.page)
        await room.listen()
        await room.say("tell Ann")
        await room.bench.until { $0.phase == .review }
        for yes in ["Yes.", "yes, do it", "OK", "go ahead"] { await room.say(yes) }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(room.bench.last.phase == .review && room.tasks == ["tell Ann"])
        await room.say("No, don't.")
        await room.bench.until { $0.ending != nil }
        #expect(await room.bench.desk.performed.isEmpty)
    }

    @Test(arguments: [("yes", true), ("Yes, please!", true), ("go ahead", true), ("do it", true), ("no", false), ("no thanks", false), ("ok, no", false), ("don’t do it", false), ("do not", false),
                      ("the second one", nil), ("yes and archive it", nil), ("", nil), ("thank you", nil)] as [(String, Bool?)])
    func readsAnswers(text: String, answer: Bool?) { #expect(Words.answer(text) == answer) }

    @Test func lettingGoOfTheKeyRunsWhatWasSaid() async {
        let room = Room([finish("done")], voice: ScriptedVoice { _ in "Sort my files." })
        await room.listen()
        room.voice.understand("sort my")
        await room.bench.until { $0.hearing?.text == "sort my" }
        await room.session.send(.finishSpeaking)
        #expect(!room.voice.isOpen)
        let end = await room.bench.until { $0.ending != nil }
        #expect(end.ending == .completed("done") && room.tasks == ["Sort my files."] && end.hearing == nil && end.input == .typing)
    }

    /// S-24: it does not stay open for good.
    @Test func itClosesByItselfWhenNobodySpeaks() async {
        var timing = Bench.quick
        timing.voice.idle = .milliseconds(200)
        let room = Room([{ _ in try await Task.sleep(for: .milliseconds(500)); return [.finished(summary: "done")] }], timing: timing)
        await room.listen()
        await room.say("sort my files")
        let end = await room.bench.until { $0.ending != nil }
        #expect(end.hearing != nil, "not while a task runs")
        let closed = await room.bench.until { $0.hearing == nil }
        #expect(closed.ending == .completed("done") && closed.voiceProblem == nil && closed.input == .typing)
        await room.until { !room.voice.isOpen }
    }

    private static let noKey = Words.sentence("\(ModelError.missingKey(provider: "OpenRouter", variable: "OPENROUTER_API_KEY"))")

    @Test func aTaskThatNeedsThePersonClosesTheMicrophone() async {
        let room = Room(change: { $0.model = "openrouter:none" })
        room.bench.shelf.models.withLock { $0 = [:] }
        await room.listen()
        await room.say("sort my files")
        let state = await room.bench.until { $0.phase == .failed(Self.noKey) && $0.hearing == nil }
        #expect(state.input == .typing)
        await room.until { !room.voice.isOpen }
        // Asking again is a new beginning.
        await room.listen()
        #expect(room.bench.last.phase == .listening)
    }

    @Test(arguments: [true, false]) func repliesAreSpokenOnlyWhenAskedFor(speaks: Bool) async {
        let room = Room([finish("Stop the music?")], voice: ScriptedVoice(speech: .milliseconds(200)) { _ in "" }, change: { $0.speaksReplies = speaks })
        await room.listen()
        await room.say("play something")
        await room.bench.until { $0.ending != nil }
        guard speaks else {
            try? await Task.sleep(for: .milliseconds(100))
            #expect(room.voice.spoken.isEmpty)
            return
        }
        await room.until { room.voice.isSpeaking }
        #expect(room.voice.spoken == ["Stop the music?"])
        // It hears itself, and does nothing.
        room.voice.understand("stop the music", isFinal: true)
        await room.until { !room.voice.isSpeaking }
        try? await Task.sleep(for: .milliseconds(200))
        #expect(room.tasks == ["play something"])
        // The next answer is cut off by a stop.
        room.bench.shelf.models.withLock { $0[Preferences().model] = ScriptedModel([finish("A very long story.")]) }
        await room.say("tell me a story")
        await room.until { room.voice.isSpeaking }
        await room.session.send(.stop)
        #expect(room.voice.spoken.count == 2)
    }

    @Test func aLongReplyIsCutAtASentence() {
        #expect(Words.aloud("Short.") == "Short.")
        let long = Words.aloud(String(repeating: "One more sentence. ", count: 40))
        #expect(long.count <= 240 && long.hasSuffix("sentence."))
    }
}
