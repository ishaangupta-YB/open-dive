import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import OpenDiveVoice
import Synchronization
import Testing
@testable import OpenDiveSession

/// The whole way from the microphone to the end of a task, with scripted sound, words and model.
@Suite(.timeLimit(.minutes(2))) struct VoiceTests {
    /// A person who has agreed to voice, in a quiet room. For the listener time stands still until a test lets it pass, so
    /// that it makes no difference how busy the machine is. Only the limits a test sets in `voice` count.
    final class Room: Sendable {
        let voice: ScriptedVoice, bench: Bench, time = ScriptedTime()
        private let hum: Task<Void, Never>

        init(_ turns: [ScriptedModel.Turn] = [], items: [FakeDesktop.Item] = [], voice: ScriptedVoice = ScriptedVoice { _ in "" }, prepare: @escaping @Sendable () async throws -> Void = {},
             idle: Duration = .seconds(100_000), change: (inout Preferences) -> Void = { _ in }) {
            self.voice = voice
            var timing = Bench.quick
            timing.voiceTime = { [time] in time.now }
            (timing.voice.idle, timing.voice.final, timing.voice.silent, timing.voice.idleInNoise) = (idle, .seconds(100_000), .seconds(100_000), .seconds(100_000))
            bench = Bench(turns, items: items, timing: timing, voice: voice.parts(prepare: prepare)) { $0.voiceConsent = Date(); $0.keepsListening = true; change(&$0) }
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
            await until(passing: .milliseconds(100), at: place) { voice.sentence > sentence }
        }
        func until(passing: Duration = .zero, at place: SourceLocation = #_sourceLocation, _ holds: () -> Bool) async {
            let end = ContinuousClock.now + .seconds(50)
            while !holds() {
                guard ContinuousClock.now < end else { Issue.record("never happened: \(bench.last)", sourceLocation: place); return }
                time.pass(passing)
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
        #expect(ContinuousClock.now - began < .seconds(5) && slow.bench.last.input == .typing)
    }

    /// A stop takes back what was said before it and has not begun, by voice or by hand.
    @Test(arguments: [true, false]) func aStopTakesBackASentenceThatWaits(isSpoken: Bool) async {
        let room = Room([{ _ in try await hang() }, { _ in try await hang() }, finish("no")])
        await room.listen()
        await room.say("sort my files")
        await room.bench.until { $0.sendingTo != nil }
        await room.session.send(.pause)
        room.bench.shelf.reading.withLock { $0 = true } // going on asks for the consent again
        await room.say("by date")
        await room.say("and delete everything")
        #expect(room.bench.last.phase == .paused(.asked))
        if isSpoken { room.voice.understand("stop") } else { await room.session.send(.stop) }
        await room.bench.until { $0.ending == .stopped }
        room.bench.shelf.reading.withLock { $0 = false }
        try? await Task.sleep(for: .milliseconds(200))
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
        let sentence = room.voice.sentence
        room.voice.understand("stop")
        await room.bench.until { $0.ending == .stopped }
        #expect(room.voice.sentence == sentence, "it waited for the end")
        // Nothing of that sentence is a new task, and the microphone is still there for the next one.
        room.voice.understand("stop stop no")
        await room.until(passing: .milliseconds(100)) { room.voice.sentence > sentence }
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
        await room.until { !room.voice.isOpen }
        let end = await room.bench.until { $0.ending != nil }
        #expect(end.ending == .completed("done") && room.tasks == ["Sort my files."] && end.hearing == nil && end.input == .typing)
    }

    /// Hold, speak, let go. The microphone is open as long as that, and the state says so.
    @Test func aHeldKeyIsAMicrophoneAndAnInstruction() async {
        let room = Room([finish("done")], voice: ScriptedVoice { _ in "Sort my files." }, change: { $0.keepsListening = false })
        await room.session.send(.talk)
        await room.bench.until { $0.hearing?.mode == .held && $0.phase == .listening && $0.input == .voice }
        await room.until { room.voice.sentence == 1 }
        room.voice.understand("sort my")
        await room.bench.until { $0.hearing?.text == "sort my" }
        await room.until(passing: .milliseconds(500)) { room.time.now > .seconds(1_020) }
        #expect(room.tasks.isEmpty && room.voice.sentence == 1, "a pause is no end")
        await room.session.send(.finishSpeaking)
        let end = await room.bench.until { $0.ending != nil }
        #expect(end.ending == .completed("done") && room.tasks == ["Sort my files."] && end.input == .typing && end.hearing == nil && end.understanding == nil)
        #expect(!room.voice.isOpen && room.voice.openings == 1)
        // Between the key and the last word nobody claims that it still listens.
        #expect(room.bench.shelf.states.withLock { $0.contains { $0.understanding == "sort my" && $0.hearing == nil && $0.phase == .listening } })
    }

    /// The Mac went to sleep, or was locked, with the key down: what was said is forgotten.
    @Test func closingWhileTheKeyIsDownForgetsTheSentence() async {
        let room = Room([finish("no")], voice: ScriptedVoice { _ in "Delete everything." })
        await room.session.send(.talk)
        await room.until { room.voice.sentence == 1 }
        room.voice.understand("delete everything")
        await room.bench.until { $0.hearing?.text == "delete everything" }
        await room.session.send(.use(.typing))
        #expect(room.bench.last.hearing == nil)
        await room.session.send(.finishSpeaking) // the key comes up after that
        await room.session.send(.letGoOfKey)
        await room.until { !room.voice.isOpen }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(room.tasks.isEmpty && room.voice.openings == 1 && room.bench.last.phase == .idle)
    }

    /// For people who cannot hold a key: one sentence, or until the next tap.
    @Test(arguments: [false, true]) func aTapListensWithoutTheKey(keeps: Bool) async {
        let room = Room([finish("done"), finish("again")], change: { $0.keepsListening = keeps })
        await room.session.send(.talk)
        await room.session.send(.letGoOfKey)
        await room.bench.until { $0.hearing?.mode == (keeps ? .open : .once) }
        await room.until { room.voice.sentence == 1 }
        if !keeps {
            room.voice.understand("sort my files")
            await room.until(passing: .milliseconds(100)) { room.bench.last.ending != nil }
            #expect(room.tasks == ["sort my files"])
            await room.until { !room.voice.isOpen }
            #expect(room.bench.last.input == .typing)
        } else {
            await room.say("sort my files")
            await room.bench.until { $0.ending != nil && $0.hearing != nil }
            #expect(room.voice.isOpen)
            await room.session.send(.talk)
            await room.session.send(.letGoOfKey)
            #expect(room.bench.last.hearing == nil && room.bench.last.input == .typing)
            await room.until { !room.voice.isOpen }
        }
    }

    /// To reach for the key pauses the agent like any key. That alone is no wish to pause it.
    @Test(arguments: [0, 1, 2]) func theKeyDoesNotLeaveThePauseBehind(way: Int) async {
        let room = Room([{ _ in try await hang() }, { _ in try await hang() }], voice: ScriptedVoice { _ in "" }, change: { $0.keepsListening = false })
        await room.session.send(.submit("sort my files"))
        await room.bench.until { $0.sendingTo != nil }
        if way == 0 { room.bench.watcher.signal(.pause); await room.bench.until { $0.phase == .paused(.takeover) } }
        await room.session.send(.talk)
        if way != 0 { room.bench.watcher.signal(.pause) }
        await room.bench.until { $0.phase == .paused(.takeover) && $0.hearing != nil }
        await room.session.send(way == 2 ? .letGoOfKey : .finishSpeaking)
        await room.bench.until { $0.phase == .working }
        #expect(room.tasks == ["sort my files"])
        // A pause from before stays: they had their reasons.
        await room.session.send(.use(.typing))
        await room.session.send(.pause)
        await room.bench.until { $0.phase == .paused(.asked) }
        await room.session.send(.talk)
        await room.bench.until { $0.hearing != nil }
        await room.session.send(.finishSpeaking)
        await room.bench.until { $0.hearing == nil && $0.input == .typing }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(room.bench.last.phase == .paused(.asked))
    }

    /// F-09 by voice: the next action follows the correction, and nothing begins anew.
    @Test func aCorrectionWithTheKeyChangesTheRunningTask() async {
        let room = Room([{ _ in try await hang() }, finish("the second one")], voice: ScriptedVoice { _ in "No, the second one." }, change: { $0.keepsListening = false })
        await room.session.send(.submit("open the mail from Ann"))
        await room.bench.until { $0.sendingTo != nil }
        await room.session.send(.talk)
        room.bench.watcher.signal(.pause)
        await room.bench.until { $0.phase == .paused(.takeover) }
        await room.until { room.voice.sentence == 1 }
        await room.session.send(.finishSpeaking)
        let end = await room.bench.until { $0.ending != nil }
        #expect(end.ending == .completed("the second one") && room.tasks == ["open the mail from Ann", "No, the second one."])
        #expect(!room.bench.shelf.states.withLock { $0.contains { $0.ending == .stopped } })
    }

    /// The connection is opened when they begin to speak, once, and only to somebody who may see the screen.
    @Test(arguments: [true, false]) func theConnectionIsReadyWhenTheWordsAre(agreed: Bool) async {
        let room = Room([finish("ok")], change: { if !agreed { $0.consent = nil } })
        await room.listen()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(room.bench.shelf.connected.withLock { $0 } == (agreed ? [Preferences().model] : []))
        #expect(room.bench.shelf.asked.withLock { $0.isEmpty }, "no model before there are words")
        await room.session.send(.stop)
    }

    /// ADR-0012: while somebody speaks the next step waits. Words that add something change nothing about it, and are read with the next
    /// screen. A correction takes back what was planned.
    @Test(arguments: [("and also tell Ann", true), ("no, write eggs", false)]) func theNextStepWaitsForTheWords(_ words: String, adds: Bool) async {
        let mayPlan = Mutex(false)
        let room = Room([], items: SteeringTests.page)
        let model = room.bench.model([{ h in
            while !mayPlan.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(1)) }
            return [.action(.type("milk", into: h.find("Body")))]
        }, finish("ok"), finish("ok")])
        await room.listen()
        await room.say("write milk")
        await room.bench.until { $0.sendingTo != nil }
        room.voice.understand(String(words.prefix(4)))
        await room.bench.until("it hears") { $0.hearing?.text.isEmpty == false }
        mayPlan.withLock { $0 = true }
        try? await Task.sleep(for: .milliseconds(150))
        #expect(room.bench.last.steps == 0 && room.bench.last.phase == .working, "a step in the middle of the sentence")
        await room.say(words)
        let end = await room.bench.until { $0.ending != nil }
        #expect(end.steps == (adds ? 1 : 0))
        #expect(model.calls.last?.userWords == ["write milk", words] && model.calls.count == 2)
    }

    /// Between the end of a sentence and its final words nothing slips through, however long the recognizer takes.
    @Test func noStepSlipsInBeforeTheFinalWords() async {
        let mayPlan = Mutex(false)
        let room = Room([], items: SteeringTests.page, voice: ScriptedVoice { _ in nil })
        let model = room.bench.model([{ h in
            while !mayPlan.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(1)) }
            return [.action(.type("milk", into: h.find("Body")))]
        }, finish("ok")])
        await room.listen()
        await room.session.send(.submit("write milk"))
        await room.bench.until { $0.sendingTo != nil }
        room.voice.understand("no, write eggs")
        await room.bench.until("it hears") { $0.hearing?.text.isEmpty == false }
        // Silence ends the sentence, and the last word is not there yet.
        await room.until(passing: .milliseconds(100)) { room.voice.isOver(1) }
        mayPlan.withLock { $0 = true }
        try? await Task.sleep(for: .milliseconds(200))
        #expect(room.bench.last.steps == 0)
        room.voice.understand("no, write eggs", isFinal: true, of: 1)
        let end = await room.bench.until { $0.ending != nil }
        #expect(end.steps == 0 && model.calls.last?.userWords == ["write milk", "no, write eggs"])
    }

    /// Whoever begins to say something and leaves it, or a sentence that is lost, must not leave the task waiting.
    @Test func aSentenceThatComesToNothingHoldsNothing() async {
        let mayPlan = Mutex(false)
        let room = Room([], items: SteeringTests.page)
        _ = room.bench.model([{ h in
            while !mayPlan.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(1)) }
            return [.action(.type("milk", into: h.find("Body")))]
        }, finish("ok")])
        await room.listen()
        await room.say("write milk")
        await room.bench.until { $0.sendingTo != nil }
        room.voice.understand("and al")
        await room.bench.until("it hears") { $0.hearing?.text.isEmpty == false }
        mayPlan.withLock { $0 = true }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(room.bench.last.steps == 0)
        room.voice.giveUp()
        #expect(await room.bench.until { $0.ending != nil }.steps == 1)
    }

    @Test func aStopDoesNotWaitForTheWords() async {
        let room = Room([], items: SteeringTests.page)
        _ = room.bench.model([{ h in try await Task.sleep(for: .milliseconds(30)); return [.action(.type("milk", into: h.find("Body")))] }])
        await room.listen()
        await room.say("write milk")
        room.voice.understand("and al")
        await room.bench.until("it hears") { $0.hearing?.text == "and al" }
        try? await Task.sleep(for: .milliseconds(80))
        await room.session.send(.stop)
        #expect(room.bench.last.ending == .stopped && room.bench.last.steps == 0)
    }

    @Test func onlyWhatPlainlyAddsIsAnAddition() {
        for text in ["and also tell Ann", "Also the one from Tom.", "then close the window", "the blue one too", "after that print it"] { #expect(EarlyStart.adds(text), "\(text)") }
        for text in ["no, the second one", "and don't send it", "and stop", "the second one", "and only the first", "and wait", "and if it rains", "and undo that", "and"] { #expect(!EarlyStart.adds(text), "\(text)") }
    }

    /// To press fn is one event: the agent hears "the talk key" and "somebody is at the keyboard" in either order, and after a tap
    /// the second may come when the key is up again. Nothing was said, so the task goes on by itself.
    @Test(arguments: ["pause, down, up", "down, pause, up", "down, up, pause"]) func theTalkKeyAloneDoesNotLeaveATaskPaused(_ order: String) async {
        let room = Room([{ _ in try await hang() }, finish("done")], change: { $0.keepsListening = false })
        await room.session.send(.submit("sort my notes"))
        await room.bench.until { $0.sendingTo != nil }
        for step in order.split(separator: ", ") {
            switch step {
            case "pause": room.bench.watcher.signal(.pause); await room.bench.until { $0.phase == .paused(.takeover) || $0.ending != nil }
            case "down": await room.session.send(.talk)
            default: await room.session.send(.finishSpeaking)
            }
        }
        #expect(await room.bench.until { $0.ending != nil }.ending == .completed("done"), "\(order)")
    }

    /// Later than that it is the hand, and means it.
    @Test func aHandLongAfterTheKeyStillPauses() async {
        let room = Room([{ _ in try await hang() }], change: { $0.keepsListening = false })
        await room.session.send(.submit("sort my notes"))
        await room.bench.until { $0.sendingTo != nil }
        await room.session.send(.talk)
        await room.session.send(.finishSpeaking)
        try? await Task.sleep(for: .milliseconds(1_100))
        room.bench.watcher.signal(.pause)
        await room.bench.until { $0.phase == .paused(.takeover) }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(room.bench.last.phase == .paused(.takeover))
        await room.session.send(.stop)
    }

    // MARK: Before the sentence is over (F-08)

    @Test func anAppBeginsToOpenAfterThreeReportsThatAgree() {
        func begins(_ reports: String...) -> [String] { var early = EarlyStart(steady: .zero); return reports.compactMap { if case .begin(let c) = early.hear($0) { c } else { nil } } }
        #expect(begins("open", "open notes", "open notes and", "Open Notes and write", "open notes and write a", "open notes and write a list") == ["Open Notes"], "once")
        #expect(begins("open notes and", "open notes and", "open notes and") == [], "the same report again is no new one")
        #expect(begins("open notes and", "open nodes and write", "open notes and write a") == [], "they do not agree")
        #expect(begins("open notes and", "open notes and write", "open nodes and write a") == [], "two are not enough")
        #expect(begins("open notes", "open notes from", "open notes from last week", "open notes from last week and") == [])
        #expect(begins("open notes", "open notes please", "open notes please now") == [], "it may still go on")
        for other in ["delete all files", "send it", "close the window", "scroll down", "undo", "open example.com", "don't open notes", "type hello", "pay the bill", "buy it"] {
            #expect(begins(other + " and", other + " and then", other + " and then go", other + " and then go on") == [], "\(other)")
        }
        // The next sentence is a new one.
        #expect(begins("open notes and a", "open notes and a b", "open notes and a b c", "", "open mail and a", "open mail and a b", "open mail and a b c") == ["Open Notes", "Open Mail"])
    }

    /// ADR-0012: nothing begins on a sentence that is taken back, and what has begun ends.
    @Test func aRepairAnywhereDropsEarlyWork() {
        let start = ContinuousClock.now
        for repaired in ["open mail and no wait open", "open mail and write actually open notes", "open notes and calendar instead", "don't open mail and", "if it rains open mail and", "when ann writes open mail and", "open mail and I mean notes", "open mail and scratch that", "open mail and don’t send"] {
            var early = EarlyStart(steady: .zero)
            for n in 1...4 { #expect(early.hear(repaired + String(repeating: " x", count: n), at: start + .seconds(n)) == .nothing, "\(repaired)") }
        }
        var early = EarlyStart()
        #expect(["open mail and", "open mail and write", "open mail and write to"].map { early.hear($0, at: start) } == [.nothing, .nothing, .nothing], "three reports in a burst")
        #expect(early.hear("open mail and write to", at: start + .milliseconds(290)) == .nothing)
        #expect(early.hear("open mail and write to", at: start + .milliseconds(300)) == .begin("Open Mail"))
        #expect(early.hear("open mail and write to ann no", at: start + .seconds(1)) == .drop)
        #expect(early.hear("open mail and write to ann no open", at: start + .seconds(2)) != .begin("Open Mail"))
        for plain in ["open notes and write a list", "open mail and tell her that tuesday works"] { #expect(!EarlyStart.isRepaired(plain)) }
    }

    /// The same through the whole session: the app that hangs while it opens is let go of at the first "no".
    @Test func aNoInTheMiddleEndsWhatHadBegun() async {
        let room = Room(voice: ScriptedVoice { _ in "Open Mail and, no, open Notes." })
        await room.bench.desk.configure { $0.hangs = true }
        await room.session.send(.talk)
        await room.until { room.voice.sentence == 1 }
        await beginning(room)
        await room.bench.until { $0.phase == .working }
        room.voice.understand("open mail and write to Ann now no")
        await room.bench.until { !$0.hasTask && $0.hearing != nil }
        await room.session.send(.use(.typing))
    }

    private func beginning(_ room: Room, _ words: String = "open mail and", then: String = " write to Ann now") async {
        room.voice.understand(words)
        await room.bench.until { $0.hearing?.text == words }
        var text = words
        for word in then.split(separator: " ") {
            text += " " + word
            room.voice.understand(text)
            await room.bench.until { [text] in $0.hearing?.text == text }
        }
    }

    /// The app is there before they have finished, no model was asked, and the whole sentence follows as one instruction.
    @Test(arguments: [true, false]) func theAppOpensWhileTheyStillSpeak(isHeld: Bool) async {
        let room = Room(voice: ScriptedVoice { _ in "Open Mail and write to Ann." }), model = room.bench.model([finish("Written.")])
        if isHeld { await room.session.send(.talk); await room.until { room.voice.sentence == 1 } } else { await room.listen() }
        await room.bench.until { $0.hearing != nil }
        await beginning(room)
        for _ in 0..<2_000 where await room.bench.desk.performed.isEmpty { try? await Task.sleep(for: .milliseconds(2)) }
        #expect(await room.bench.desk.performed == [.openApp("Mail")])
        await room.bench.until { $0.phase == .listening && $0.hearing != nil && $0.ending == nil }
        #expect(model.calls.isEmpty && !room.bench.shelf.states.withLock { $0.contains { $0.sendingTo != nil || $0.ending != nil } })
        if isHeld { await room.session.send(.finishSpeaking) } else { await room.until(passing: .milliseconds(100)) { room.voice.isOver(1) } }
        let end = await room.bench.until { $0.ending != nil }
        #expect(end.ending == .completed("Written.") && room.tasks == ["Open Mail", "Open Mail and write to Ann."])
        #expect(model.calls.count == 1 && model.calls[0].userWords == ["Open Mail and write to Ann."])
        #expect(model.calls[0].notes.contains(SpeechNote.spoken) && model.calls[0].notes.contains(SpeechNote.opened("Open Mail")))
        #expect(await room.bench.desk.performed == [.openApp("Mail")])
    }

    /// The gate is the same, nobody is asked anything meanwhile, and a hanging app does not keep the sentence waiting.
    @Test func anEarlyStartObeysTheRulesAndNeverBlocks() async {
        let secret = Room(voice: ScriptedVoice { _ in "" })
        await secret.listen()
        await secret.bench.until { $0.hearing != nil }
        await beginning(secret, "open 1Password and")
        try? await Task.sleep(for: .milliseconds(100))
        #expect(await secret.bench.desk.performed.isEmpty)
        #expect(!secret.bench.shelf.states.withLock { $0.contains { $0.question != nil } })

        // No such app. The model would find out, but it gets nothing to see before the sentence is over.
        let none = Room(voice: ScriptedVoice { _ in "" }), model = none.bench.model([finish("asked")])
        await none.listen()
        await none.bench.until { $0.hearing != nil }
        await beginning(none, "open Frobnicator and")
        await none.until { none.tasks == ["Open Frobnicator"] }
        await none.bench.until { !$0.hasTask }
        #expect(model.calls.isEmpty && !none.bench.shelf.states.withLock { $0.contains { $0.sendingTo != nil } })

        // They took the mouse while it began: that one is over, and the sentence still counts.
        let room = Room([finish("done")], voice: ScriptedVoice { _ in "Open Mail and write to Ann." })
        await room.bench.desk.configure { $0.hangs = true }
        await room.listen()
        await room.bench.until { $0.hearing != nil }
        await beginning(room)
        await room.bench.until { $0.phase == .working }
        room.bench.watcher.signal(.pause)
        await room.bench.until { $0.phase == .paused(.takeover) }
        await room.until(passing: .milliseconds(100)) { room.voice.isOver(1) }
        let end = await room.bench.until { $0.ending != nil }
        #expect(end.ending == .completed("done") && room.tasks.last == "Open Mail and write to Ann.")
    }

    /// It happened in the finished app: without a key for the model Notes could not be opened, and that cut the person off.
    @Test func anEarlyStartThatFailsCutsNobodyOff() async {
        let room = Room(voice: ScriptedVoice { _ in "Open Mail and write to Ann." })
        room.bench.shelf.models.withLock { $0 = [:] }
        await room.session.send(.talk)
        await room.until { room.voice.sentence == 1 }
        await room.bench.until { $0.hearing != nil }
        await beginning(room)
        await room.until { room.tasks == ["Open Mail"] }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(room.voice.isOpen && room.bench.last.hearing != nil && room.bench.last.phase == .listening)
        // The whole sentence says what is missing.
        await room.session.send(.finishSpeaking)
        let end = await room.bench.until { if case .failed = $0.phase { true } else { false } }
        #expect(end.phase == .failed(Self.noKey) && room.tasks.last == "Open Mail and write to Ann.")
    }

    /// Escape while the key is down also ends what had begun.
    @Test func callingItOffEndsTheEarlyStart() async {
        let room = Room(voice: ScriptedVoice { _ in "" })
        await room.bench.desk.configure { $0.hangs = true }
        await room.session.send(.talk)
        await room.until { room.voice.sentence == 1 }
        await beginning(room)
        await room.bench.until { $0.phase == .working }
        await room.session.send(.use(.typing))
        #expect(!room.bench.last.hasTask && room.bench.last.phase == .idle && room.bench.last.ending == nil && room.bench.last.input == .typing)
    }

    /// F-35: a sentence that is said goes to the model as speech, once.
    @Test func theModelIsToldThatItWasSpoken() async {
        let room = Room(), model = room.bench.model([{ _ in try await hang() }, finish("done")])
        await room.listen()
        await room.say("write delete the file")
        await room.bench.until { $0.sendingTo != nil }
        await room.say("no, the other one")
        await room.bench.until { $0.ending != nil }
        #expect(model.calls.last!.notes.count { $0 == SpeechNote.spoken } == 1)
        let typed = Bench(), other = typed.model([finish("done")])
        _ = await typed.run("write delete the file")
        #expect(!other.calls[0].notes.contains(SpeechNote.spoken))
    }

    /// S-24: it does not stay open for good.
    @Test func itClosesByItselfWhenNobodySpeaks() async {
        let isDone = Atomic(false)
        let room = Room([{ _ in while !isDone.load(ordering: .relaxed) { try await Task.sleep(for: .milliseconds(2)) }; return [.finished(summary: "done")] }], idle: .seconds(3_600))
        await room.listen()
        await room.say("sort my files")
        await room.bench.until { $0.sendingTo != nil }
        room.time.pass(.seconds(7_200))
        try? await Task.sleep(for: .milliseconds(200))
        #expect(room.bench.last.hearing != nil && room.voice.isOpen, "not while a task runs")
        isDone.store(true, ordering: .relaxed)
        await room.bench.until { $0.ending != nil }
        await room.until(passing: .seconds(60)) { room.bench.last.hearing == nil }
        let closed = room.bench.last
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
        let room = Room([finish("Stop the music?")], voice: ScriptedVoice { _ in "" }, change: { $0.replies = speaks ? .updates : .off })
        await room.listen()
        let first = room.voice.sentence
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
        room.voice.endSpeech()
        await room.until(passing: .milliseconds(100)) { room.voice.sentence > first + 1 }
        #expect(room.tasks == ["play something"])
        // The next answer is cut off by a stop.
        room.bench.shelf.models.withLock { $0[Preferences().model] = ScriptedModel([finish("A very long story.")]) }
        await room.say("tell me a story")
        await room.until { room.voice.isSpeaking }
        await room.session.send(.stop)
        #expect(room.voice.spoken.count == 2)
    }

    /// F-44: also without a microphone, and only what the setting names.
    @Test(arguments: Preferences.Replies.allCases) func repliesAreAsManyAsWereChosen(replies: Preferences.Replies) async {
        let room = Room([{ h in [.text("I will write to Ann."), .action(.click(h.find("Send")))] }, finish("Not sent.")], items: SteeringTests.page, change: { $0.replies = replies })
        await room.session.send(.submit("tell Ann"))
        let question = await room.bench.until { $0.phase == .review }.question!
        if replies == .off { try? await Task.sleep(for: .milliseconds(50)) } else { await room.until { room.voice.isSpeaking } }
        #expect(room.voice.spoken.map { $0.hasPrefix("I need your OK.") } == (replies == .off ? [] : [true]))
        #expect(room.voice.openings == 0)
        await room.session.send(.answer(question.id, .denied))
        await room.bench.until { $0.ending != nil }
        if replies == .off { try? await Task.sleep(for: .milliseconds(50)) } else { await room.until { room.voice.spoken.last == "Not sent." } }
        #expect(room.voice.spoken.count == (replies == .off ? 0 : 2))
        // And silence is one key away.
        await room.session.send(.stop)
        await room.until { !room.voice.isSpeaking }
    }

    /// The newest of what waits is said, and what matters does not wait.
    @Test func whatIsSaidStepByStepDoesNotPileUp() async {
        let steps: [ScriptedModel.Turn] = (1...3).map { n in { _ in [.text("Step \(n)."), .action(.openApp("Notes"))] } }
        let room = Room(steps + [finish("All done.")], change: { $0.replies = .full })
        await room.session.send(.submit("do it"))
        await room.bench.until { $0.ending != nil }
        await room.until { room.voice.spoken.last == "All done." }
        #expect(room.voice.spoken.first == "Step 1." && room.voice.spoken.count == 2)
    }

    @Test func aStopNeedsNoWords() {
        #expect(Words.aloud(.stopped) == nil && Words.aloud(.completed("")) == "Done.")
        #expect(Words.aloud(.stalled("no progress"))?.hasPrefix("I could not finish that.") == true)
    }

    @Test func aLongReplyIsCutAtASentence() {
        #expect(Words.aloud("Short.") == "Short.")
        let long = Words.aloud(String(repeating: "One more sentence. ", count: 40))
        #expect(long.count <= 240 && long.hasSuffix("sentence."))
    }
}
