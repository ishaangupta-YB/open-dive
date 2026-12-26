import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import OpenDiveVoice
import Synchronization
import Testing
@testable import OpenDiveSession

@Suite(.timeLimit(.minutes(2))) struct VoiceReviewTests {
    @Test func twoHeldSentencesInARow() async {
        let voice = ScriptedVoice(last: { _ in nil }), room = VoiceTests.Room([finish("one"), finish("two")], voice: voice)
        await room.session.send(.talk)
        await room.bench.until { $0.hearing != nil }
        await room.until { voice.sentence > 0 }
        voice.understand("open the first")
        await room.bench.until { $0.hearing?.text == "open the first" }
        await room.session.send(.finishSpeaking)
        await room.bench.until { $0.understanding != nil }
        // The next hold, before the last word on the first has come.
        await room.session.send(.talk)
        voice.understand("open the first", isFinal: true, of: 1)
        await room.bench.until { $0.ending != nil }
        for _ in 0..<50 { room.time.pass(.milliseconds(20)); try? await Task.sleep(for: .milliseconds(10)) }
        #expect(voice.isOpen, "the key is down, they speak, and nothing listens")
        await room.session.send(.finishSpeaking)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(voice.openings == 2 || room.bench.last.voiceProblem != nil, "nor is it said")
    }

    /// Commands go one after the other, so one that waits keeps the microphone from closing.
    @Test func closingWaitsForNoOtherSentence() async {
        let voice = ScriptedVoice { $0 == 1 ? "Open Mail and write to Ann." : "" }, room = VoiceTests.Room([finish("no")], voice: voice)
        await room.bench.desk.configure { $0.hangs = true } // the app that opens early takes its time
        await room.session.send(.talk)
        await room.bench.until { $0.hearing?.isShared == false }
        await room.until { voice.sentence > 0 }
        for t in ["open mail and", "open mail and write", "open mail and write to", "open mail and write to Ann"] { voice.understand(t); await room.bench.until { $0.hearing?.text == t } }
        await room.bench.until { $0.phase == .working }
        await room.session.send(.finishSpeaking)
        await room.bench.until { $0.input == .typing }
        let began = ContinuousClock.now
        // As `Session` sends them: a tap, and then the Mac is locked.
        await room.session.send(.talk)
        await room.session.send(.letGoOfKey)
        await room.session.send(.use(.typing))
        let took = ContinuousClock.now - began
        #expect(took < .seconds(1))
    }

    @Test func extraTapAfterASentence() async {
        let voice = ScriptedVoice(last: { _ in nil }), room = VoiceTests.Room([finish("one")], voice: voice)
        await room.session.send(.talk)
        await room.bench.until { $0.hearing != nil }
        await room.until { voice.sentence > 0 }
        voice.understand("open the first")
        await room.bench.until { $0.hearing?.text == "open the first" }
        await room.session.send(.finishSpeaking)
        await room.bench.until { $0.understanding != nil }
        await room.session.send(.talk)
        await room.session.send(.letGoOfKey)
        voice.understand("open the first", isFinal: true, of: 1)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(room.tasks == ["open the first"] || room.bench.last.voiceProblem != nil, "\(room.bench.last)")
    }
}
