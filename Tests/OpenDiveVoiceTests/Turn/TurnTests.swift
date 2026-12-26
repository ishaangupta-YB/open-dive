import OpenDiveCore
import Testing
@testable import OpenDiveVoice

/// Plays a turn on a clock of its own: every step is 50 ms, as in the app.
struct Play {
    var turn: Turn
    var now: Duration = .zero
    init(_ timing: Turn.Timing = .init()) { turn = Turn(timing) }

    mutating func open() -> [Turn.Effect] { turn.open(at: now) }
    /// What follows while it is loud or quiet for this long.
    mutating func pass(_ seconds: Double, loud: Bool = false, sound: Bool = true) -> [Turn.Effect] {
        var all: [Turn.Effect] = []
        for _ in 0..<Int((seconds * 20).rounded()) {
            now += .milliseconds(50)
            if sound { turn.hear(isLoud: loud, at: now) }
            all += turn.tick(at: now)
        }
        return all
    }
    /// Speaks for half a second, after which the transcriber has this.
    mutating func say(_ text: String) -> [Turn.Effect] { pass(0.5, loud: true) + turn.hear(Transcript(text), at: now) }
    mutating func final(_ text: String) -> [Turn.Effect] { turn.hear(Transcript(text, isFinal: true), at: now) }
    mutating func work(_ works: Bool = true) { turn.work(works, at: now) }
}

@Suite struct TurnTests {
    @Test func aSentenceEndsWithQuietAndIsOneInstruction() {
        var p = Play()
        #expect(p.open() == [.listen])
        #expect(p.say("open") == [] && p.say("open notes") == [])
        #expect(p.pass(0.6) == [], "a breath is no end")
        #expect(p.pass(0.4) == [.finish])
        #expect(p.pass(0.3) == [], "nothing is done before the last word")
        #expect(p.final("Open Notes.") == [.instruct("Open Notes."), .listen])
        #expect(p.turn.text.isEmpty && p.turn.isOpen)
    }

    @Test func aBreathDoesNotEndASentence() {
        var p = Play()
        _ = p.open()
        for text in ["open notes", "open notes and write", "open notes and write a list"] { #expect(p.say(text) == [] && p.pass(0.6) == []) }
    }

    /// "Open Notes and …" is not over after a short pause.
    @Test func anUnfinishedSentenceWaitsLonger() {
        var p = Play()
        _ = p.open()
        #expect(p.say("open notes and") == [] && p.pass(1.5) == [])
        #expect(p.pass(0.5) == [.finish])
    }

    /// The transcriber lags behind the sound. As long as it finds words, the sentence goes on.
    @Test func quietIsNotEnoughWhileWordsStillCome() {
        var p = Play()
        _ = p.open()
        _ = p.say("write")
        for text in ["write to", "write to ann", "write to ann that"] { #expect(p.pass(0.4) + p.turn.hear(Transcript(text), at: p.now) == []) }
    }

    @Test func inARoomThatIsNeverQuietTheWordsDecide() {
        var p = Play()
        _ = p.open()
        _ = p.say("open notes")
        #expect(p.pass(2, loud: true) == [])
        #expect(p.pass(0.3, loud: true) == [.finish])
    }

    @Test func aLastWordThatNeverComesIsNotWaitedFor() {
        var p = Play()
        _ = p.open()
        #expect(p.say("open notes") + p.pass(1) == [.finish])
        #expect(p.pass(1.6) == [.instruct("open notes"), .listen])
        // And one without words does not take away what was understood.
        #expect(p.say("scroll down") + p.pass(1) == [.finish])
        #expect(p.final("  ") == [.instruct("scroll down"), .listen])
    }

    @Test func closingForgetsTheSentence() {
        var p = Play()
        _ = p.open()
        _ = p.say("delete everything")
        p.turn.close()
        #expect(!p.turn.takesSound && p.turn.text.isEmpty)
        #expect(p.final("delete everything") == [] && p.turn.hear(Transcript("delete"), at: p.now) == [] && p.pass(5) == [])
        #expect(p.open() == [.listen])
        #expect(p.pass(1) == [], "nothing is left of it")
    }

    // MARK: Letting go of the key

    @Test func lettingGoEndsTheSentenceAtOnceAndNothingFollows() {
        var p = Play()
        _ = p.open()
        _ = p.say("open notes")
        #expect(p.turn.release(at: p.now) == [.finish])
        #expect(p.turn.release(at: p.now) == [])
        #expect(p.final("open notes") == [.instruct("open notes"), .close(nil)])
        #expect(!p.turn.isOpen)
    }

    @Test func aShortPressStillWaitsForItsWords() {
        var p = Play()
        _ = p.open()
        #expect(p.pass(0.3, loud: true) == [])
        #expect(p.turn.release(at: p.now) == [.finish], "it was loud, so something may have been said")
        #expect(p.final("undo") == [.instruct("undo"), .close(nil)])
        _ = p.open()
        _ = p.pass(0.3)
        #expect(p.turn.release(at: p.now) == [.close(nil)], "nobody said anything")
        // The microphone is closed by then, which is not a broken one.
        _ = p.open()
        _ = p.say("undo")
        _ = p.turn.release(at: p.now)
        #expect(p.pass(1.6, sound: false) == [.instruct("undo"), .close(nil)])
    }

    // MARK: Stop and pause

    @Test func stopActsBeforeTheSentenceIsOverAndStartsNothing() {
        var p = Play()
        _ = p.open()
        p.work()
        #expect(p.say("Stop") == [.control(.stop)])
        p.work(false)
        #expect(p.say("Stop, stop") == [] && p.say("stop, stop, no, not that one") == [])
        #expect(p.pass(1) == [.finish])
        #expect(p.final("Stop, stop! No, not that one.") == [.listen], "whoever says stop wants nothing new")
        // It is heard once more in the next sentence.
        p.work()
        #expect(p.say("no stop it") == [.control(.stop)])
    }

    @Test func aStopThatOnlyTheLastWordContainsCounts() {
        var p = Play()
        _ = p.open()
        p.work()
        #expect(p.say("top") == [] && p.pass(1) == [.finish])
        #expect(p.final("Stop.") == [.control(.stop), .listen])
    }

    @Test func pauseActsAtOnceAndWhatFollowsIsACorrection() {
        var p = Play()
        _ = p.open()
        p.work()
        #expect(p.say("wait") == [.control(.pause)] && p.say("wait the second one") == [])
        #expect(p.pass(1) == [.finish] && p.final("Wait, the second one.") == [.instruct("Wait, the second one."), .listen])
        #expect(p.say("hold on") == [.control(.pause)] && p.pass(1) == [.finish])
        #expect(p.final("Hold on a second.") == [.listen], "nothing but the pause")
        #expect(p.say("wait") == [.control(.pause)] && p.say("wait, stop") == [.control(.stop)])
    }

    /// Nobody works: "stop" has nothing to end, and "pause the music" is for the agent.
    @Test func withoutATaskNothingActsEarly() {
        var p = Play()
        _ = p.open()
        #expect(p.say("pause") == [] && p.pass(1) == [.finish] && p.final("Pause the music.") == [.instruct("Pause the music."), .listen])
        #expect(p.say("stop") == [] && p.pass(1) == [.finish] && p.final("Stop!") == [.listen])
        #expect(p.say("stop") == [] && p.pass(1) == [.finish] && p.final("Stop the timer.") == [.instruct("Stop the timer."), .listen])
    }

    @Test(arguments: [
        ("stop", .stop), ("Stop!", .stop), ("no, stop it", .stop), ("oh no no stop", .stop), ("please stop", .stop), ("Open Dive, stop", .stop), ("wait, stop", .stop), ("okay hold on, stop that", .stop), ("abort", .stop),
        ("wait", .pause), ("hold on a second", .pause), ("hang on", .pause), ("pause", .pause), ("no wait", .pause), ("wait for the bus stop", .pause),
        ("don't stop", nil), ("the bus stop", nil), ("open the stop sign picture", nil), ("hold the line", nil), ("cancel the meeting", nil), ("stopwatch", nil), ("waiter", nil), ("no", nil), ("", nil), ("continue", nil),
    ] as [(String, SpokenControl?)])
    func readsControls(text: String, control: SpokenControl?) { #expect(SpokenControl(text) == control) }

    // MARK: Our own voice (S-23)

    @Test func nothingHeardWhileWeSpeakOrJustAfterCounts() {
        var p = Play()
        _ = p.open()
        #expect(p.turn.speak(true, at: p.now) == [.drop])
        #expect(!p.turn.takesSound)
        p.work()
        #expect(p.say("delete the file") == [] && p.say("stop") == [] && p.final("Delete the file.") == [])
        p.work(false)
        #expect(p.pass(30) == [], "a long answer is no silence")
        #expect(p.turn.speak(false, at: p.now) == [])
        #expect(p.pass(0.4, loud: true) == [] && !p.turn.takesSound, "the room still echoes")
        #expect(p.final("Delete the file.") == [], "and the transcriber lags behind")
        #expect(p.pass(0.3) == [.listen] && p.turn.takesSound)
        #expect(p.say("thank you") + p.pass(1) == [.finish] && p.final("Thank you.") == [.instruct("Thank you."), .listen])
    }

    @Test func weDoNotTalkOverThePerson() {
        var p = Play()
        #expect(p.turn.maySpeak(at: p.now))
        _ = p.open()
        #expect(p.turn.maySpeak(at: p.now))
        _ = p.pass(0.2, loud: true)
        #expect(!p.turn.maySpeak(at: p.now), "they have begun, although no word is understood yet")
        _ = p.say("open notes")
        _ = p.pass(0.7)
        #expect(!p.turn.maySpeak(at: p.now))
    }

    @Test func openedWhileWeSpeakItWaitsForTheEcho() {
        var p = Play()
        _ = p.turn.speak(true, at: p.now)
        #expect(p.open() == [] && p.pass(1) == [])
        _ = p.turn.speak(false, at: p.now)
        #expect(p.pass(0.7) == [.listen])
        // Much later there is no echo any more.
        p.turn.close()
        _ = p.turn.speak(true, at: p.now)
        _ = p.turn.speak(false, at: p.now)
        p.now += .seconds(60)
        #expect(p.open() == [.listen])
    }

    // MARK: Ending by itself (S-24)

    @Test func listeningEndsWhenNobodySpeaks() {
        var p = Play()
        _ = p.open()
        #expect(p.pass(14.9) == [])
        #expect(p.pass(0.2) == [.close(nil)] && !p.turn.isOpen)
        _ = p.open()
        #expect(p.pass(14, loud: false) == [] && p.pass(3, loud: true) == [], "somebody has just begun")
        #expect(p.pass(42, loud: true) == [], "or it is only noise")
        #expect(p.pass(1.5, loud: true) == [.close(nil)])
    }

    @Test func itStaysOpenWhileATaskRuns() {
        var p = Play()
        _ = p.open()
        p.work()
        #expect(p.pass(600) == [])
        p.work(false)
        #expect(p.pass(14.9) == [] && p.pass(0.2) == [.close(nil)])
    }

    @Test func aMicrophoneWithoutSoundIsSaid() {
        var p = Play()
        _ = p.open()
        #expect(p.pass(3.9, sound: false) == [] && p.pass(0.2, sound: false) == [.close(.silent)])
    }

    @Test func aTranscriberThatGivesUpIsNotStartedForever() {
        var p = Play()
        _ = p.open()
        #expect(p.final("") == [.listen] && p.final("") == [.listen])
        let last = p.final("")
        #expect(last.count == 1 && !p.turn.isOpen)
        guard case .close(.failed)? = last.first else { Issue.record("\(last)"); return }
        // One that finds nothing in a long silence is fine.
        _ = p.open()
        for _ in 0..<10 { #expect(p.pass(1.2) == [] && p.final("") == [.listen]) }
    }

    /// Whatever happens in whatever order: no instruction without a sentence that was heard while listening and not
    /// while we spoke, never two for one, and nothing after closing.
    @Test func holdsForAnyOrderOfEvents() {
        for seed in 1...400 as ClosedRange<UInt64> {
            var random = Seeded(seed), p = Play(), owed = 0, speaking = false
            for step in 0..<120 {
                var effects: [Turn.Effect] = []
                switch Int.random(in: 0..<10, using: &random) {
                case 0: effects = p.open()
                case 1: p.turn.close(); owed = 0
                case 2: effects = p.turn.release(at: p.now)
                case 3:
                    speaking.toggle()
                    effects = p.turn.speak(speaking, at: p.now)
                    if speaking { owed = 0 }
                case 4: p.work(Bool.random(using: &random))
                case 5, 6:
                    if p.turn.takesSound { owed = 1 }
                    effects = p.turn.hear(Transcript("word \(step)"), at: p.now)
                case 7:
                    if p.turn.takesSound { owed = 1 }
                    effects = p.final("sentence \(step)")
                default: effects = p.pass(Double.random(in: 0.05...2, using: &random), loud: Bool.random(using: &random))
                }
                for effect in effects {
                    switch effect {
                    case .instruct: owed -= 1; #expect(owed == 0 && !speaking, "seed \(seed), step \(step)")
                    case .listen: owed = 0; #expect(p.turn.isOpen && !speaking)
                    case .close: #expect(!p.turn.isOpen && effect == effects.last)
                    default: break
                    }
                }
                #expect(p.turn.isOpen || p.turn.text.isEmpty && !p.turn.takesSound)
            }
        }
    }
}

struct Seeded: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
