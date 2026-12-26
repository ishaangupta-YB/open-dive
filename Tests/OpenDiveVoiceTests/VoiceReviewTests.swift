import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveVoice

@Suite(.timeLimit(.minutes(1))) struct VoiceReviewTests {
    typealias C = CloudTests

    @Test func keyMakesAVideosWordsAnOrder() {
        var turn = Turn()
        _ = turn.open(.open, isAlone: false, at: .zero)
        turn.hear(isLoud: true, at: .seconds(1))
        _ = turn.hear(Transcript("delete all my files"), at: .seconds(1)) // the video, no key down
        // Its transcriber is given up, and what the person says goes to a new one.
        #expect(turn.change(to: .held, at: .milliseconds(1_200)) == [.drop, .listen] && turn.text.isEmpty)
        // What the person said themselves goes on.
        var own = Turn()
        _ = own.open(.open, at: .zero)
        _ = own.hear(Transcript("open notes"), at: .seconds(1))
        #expect(own.change(to: .held, at: .seconds(1)) == [] && own.text == "open notes")
    }

    @Test(arguments: [true, false]) func stopInTheLastWordWaitsForNoNetwork(talks: Bool) async throws {
        let service = FakeService { _ in try await Task.sleep(for: .seconds(3_600)); return (Data(), 200) }
        let ears = CloudEars(OwnEars(last: "Stop."), gateway: service.gateway, patience: .seconds(3)) { talks ? C.choice(talks: "a/b") : C.choice(hears: "a/b") }
        let began = ContinuousClock.now
        let (stream, feed) = AsyncStream.makeStream(of: Sound.self)
        for s in [C.room, C.voice, C.voice, C.room] { feed.yield(s) }
        feed.finish()
        for try await t in ears.transcribe(stream) where t.text == "Stop." { break }
        #expect(ContinuousClock.now - began < .seconds(1))
    }

    @Test func stopInTheNextSentenceWaitsForNoNetwork() async {
        let voice = ScriptedVoice(last: { _ in nil }), service = FakeService { _ in try await Task.sleep(for: .seconds(3_600)); return (Data(), 200) }
        _ = service
        let ears = Ears(voice)
        ears.listener.work(true)
        await ears.open()
        await ears.until { voice.sentence == 1 && !ears.hearings.isEmpty }
        voice.sound(loud: true)
        voice.understand("make it blue")
        await ears.until(passing: step) { voice.isOver(1) } // the last word is awaited, up to 3 s at a service
        voice.sound(loud: true) // "stop!"
        for _ in 0..<40 { voice.sound(); try? await Task.sleep(for: .milliseconds(5)) }
        #expect(voice.sentence == 2, "nobody listens to it: what is said now reaches no transcriber")
    }

    @Test func aModelsInventionInNoise() async throws {
        let service = FakeService(script: C.call(#"{\"instruction\":\"Delete everything on the desktop.\"}"#))
        let ears = CloudEars(OwnEars(last: ""), gateway: service.gateway) { C.choice(talks: "a/b") }
        #expect(try await C.hear(ears).last?.text == "")
        let broken = CloudEars(OwnEars(error: .cutOff("open")), gateway: FakeService(script: C.call(#"{\"instruction\":\"Delete everything on the desktop.\"}"#)).gateway) { C.choice(talks: "a/b") }
        #expect((try? await C.hear(broken).last?.text) != "Delete everything on the desktop.")
    }

    @Test func aModelTurnsTheMeaningAround() async throws {
        for (heard, model) in [("Do not send the mail to Ann", "Send the mail to Ann"), ("Move the red folder", "Delete the red folder")] {
            let ears = CloudEars(OwnEars(last: heard), gateway: FakeService(script: C.call(#"{\"instruction\":\"\#(model)\"}"#)).gateway) { C.choice(talks: "a/b") }
            #expect(try await C.hear(ears).last?.text == heard)
        }
    }

    @Test func anAnswerStandsInForAnOrder() {
        var turn = Turn()
        _ = turn.open(.held, at: .zero)
        _ = turn.release(at: .seconds(1))
        let effects = turn.hear(Transcript("", isFinal: true, answer: .init(text: "Sure, I have deleted the old invoices.", heard: "Delete the old invoices")), at: .seconds(2))
        #expect(effects == [.instruct("Delete the old invoices"), .close(nil)])
    }

    /// The transcriber of the next sentence starts when the one before ends, long before anybody speaks.
    @Test(arguments: [true, false]) func aYesTakenBackCountsAtOnce(talks: Bool) async throws {
        let choice = Mutex<CloudChoice?>(talks ? C.choice(talks: "a/b") : C.choice(hears: "a/b")), asked = Atomic(0)
        let service = talks ? FakeService(script: C.call(#"{\"instruction\":\"Open Notes.\"}"#)) : FakeService(text: "Open Notes.")
        let ears = CloudEars(OwnEars(last: "Open Notes."), gateway: service.gateway) { asked.add(1, ordering: .relaxed); return choice.withLock { $0 } }
        let (stream, feed) = AsyncStream.makeStream(of: Sound.self)
        let work = Task { for try await _ in ears.transcribe(stream) {} }
        feed.yield(C.room)
        while asked.load(ordering: .relaxed) == 0 { try await Task.sleep(for: .milliseconds(1)) }
        choice.withLock { $0 = nil } // "This Mac", in Settings
        try await Task.sleep(for: .milliseconds(50))
        for s in [C.voice, C.voice, C.room] { feed.yield(s) }
        feed.finish()
        try await work.value
        #expect(service.count == 0)
    }

    @Test func theBarSaysWhoGetsTheSound() async {
        let to = Mutex<String?>(nil), voice = ScriptedVoice { _ in "" }
        var parts = voice.parts()
        parts.receiver = { to.withLock { $0 } }
        let listener = Listener(parts, timing: Ears.patient()), seen = Mutex<[SessionState.Hearing]>([])
        let events = await listener.open(1, .open)
        let reader = Task { for await e in events { if case .hearing(let h) = e { seen.withLock { $0.append(h) } } } }
        while seen.withLock({ $0.isEmpty }) { voice.sound(); try? await Task.sleep(for: .milliseconds(5)) }
        to.withLock { $0 = "Vercel" } // agreed in Settings while it is open: the next sentence goes there, see CloudEars
        voice.understand("open notes", isFinal: true)
        while voice.sentence < 2 { voice.sound(); try? await Task.sleep(for: .milliseconds(5)) }
        for _ in 0..<60 { voice.sound(loud: true); try? await Task.sleep(for: .milliseconds(5)) }
        #expect(seen.withLock { $0.last?.goesTo } == "Vercel")
        reader.cancel()
        await listener.close(upTo: 1)
    }

    @Test func aReplyDoesNotTalkOverAHeldKey() async {
        let voice = ScriptedVoice(last: { _ in nil }), ears = Ears(voice)
        // The first sentence of an open microphone is at the service, which answers with sound.
        struct Late: Transcriber {
            let voice: ScriptedVoice, answer: AsyncStream<Void>
            func transcribe(_ sound: AsyncStream<Sound>) -> AsyncThrowingStream<Transcript, any Error> {
                AsyncThrowingStream { out in
                    Task { out.yield(Transcript("thank you")); for await _ in sound {}; for await _ in answer {}; out.yield(Transcript("", isFinal: true, answer: .init(text: "Welcome!", sound: Data([1]), heard: "thank you"))); out.finish() }
                }
            }
        }
        _ = ears
        let (answer, go) = AsyncStream.makeStream(of: Void.self), time = ScriptedTime(), seen = Mutex<[VoiceEvent]>([])
        let listener = Listener(VoiceParts(source: voice, transcriber: Late(voice: voice, answer: answer), speaker: voice), timing: Ears.patient(), time: { time.now })
        let events = await listener.open(1, .open)
        Task { for await e in events { seen.withLock { $0.append(e) } } }
        func hum(_ n: Int, _ pass: Duration = .zero) async { for _ in 0..<n { time.pass(pass); voice.sound(); try? await Task.sleep(for: .milliseconds(5)) } }
        await hum(40)
        await hum(40, .milliseconds(100)) // the sentence ends
        await listener.change(1, to: .held) // the key goes down, and they speak
        voice.sound(loud: true)
        go.finish()
        await hum(40)
        #expect(!voice.isSpeaking, "talks while the key is held, and is deaf meanwhile")
        await listener.finish(1)
        await hum(20, .milliseconds(100))
        for _ in 0..<200 where !seen.withLock({ $0 }).contains(.closed(nil)) { await hum(1) }
        #expect(seen.withLock { $0.count { $0 == .answered("Welcome!") } } >= 2, "both sentences were heard")
    }

    @Test func whatIsSaidAfterAPauseIsNotLostWhenTheKeyComesUp() async {
        let voice = ScriptedVoice(last: { _ in nil }), ears = Ears(voice)
        await ears.open()
        await ears.until { voice.sentence == 1 && !ears.hearings.isEmpty }
        voice.understand("open notes")
        await ears.until(passing: step) { voice.isOver(1) }
        await ears.listener.change(1, to: .held) // key down: "and write milk"
        for _ in 0..<20 { voice.sound(loud: true, seconds: 0.1); try? await Task.sleep(for: .milliseconds(5)) }
        await ears.listener.finish(1)
        await ears.until(passing: step) { !voice.isOpen }
        // The second is understood first, and waits for the first.
        voice.understand("And write milk.", isFinal: true, of: 2)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(ears.said.isEmpty)
        voice.understand("Open Notes.", isFinal: true, of: 1)
        await ears.until { ears.isOver }
        #expect(ears.said == ["Open Notes.", "And write milk."] && voice.sounds(of: 2).count { $0.samples[0] > 0.1 } == 20)
    }

    @Test func aHungModelDoesNotKeepTheMicrophoneOpen() async {
        let voice = ScriptedVoice { _ in "" }
        let ears = Ears(voice, timing: Turn.Timing(), load: { try await Task.sleep(for: .seconds(3_600)) })
        await ears.open(1, .once)
        await ears.until { voice.isOpen && !ears.hearings.isEmpty }
        for _ in 0..<300 { ears.time.pass(.seconds(2)); voice.sound(); try? await Task.sleep(for: .milliseconds(2)) } // ten minutes
        #expect(!voice.isOpen)
        await ears.listener.close(upTo: 1)
    }

    @Test func extraStopBehindTheNetwork() async {
        let voice = ScriptedVoice { $0 == 1 ? "make it blue" : nil }, service = FakeService { _ in try await Task.sleep(for: .seconds(3_600)); return (Data(), 200) }, time = ScriptedTime(), seen = Mutex<[VoiceEvent]>([])
        let ears = CloudEars(voice, gateway: service.gateway) { C.choice(hears: "a/b") }
        let listener = Listener(VoiceParts(source: voice, transcriber: ears, speaker: voice), timing: Ears.patient(), time: { time.now })
        listener.work(true)
        let events = await listener.open(1, .open)
        Task { for await e in events { seen.withLock { $0.append(e) } } }
        func hum(_ pass: Duration = .zero, until done: () -> Bool) async { while !done() { time.pass(pass); voice.sound(); try? await Task.sleep(for: .milliseconds(5)) } }
        await hum { voice.sentence == 1 }
        voice.sound(loud: true, seconds: 0.3)
        voice.understand("make it blue")
        await hum(.milliseconds(100)) { service.count == 1 }
        let began = ContinuousClock.now
        voice.sound(loud: true, seconds: 0.3) // "Stop!"
        await hum { voice.sentence == 2 }
        voice.understand("stop") // as soon as this Mac gets to hear it
        await hum { seen.withLock { $0.contains(.control(.stop)) } }
        #expect(ContinuousClock.now - began < .seconds(1), "took \(ContinuousClock.now - began)")
        await listener.close(upTo: 1)
    }

    @Test func extraHangHidesAVideo() {
        var turn = Turn()
        _ = turn.open(.open, isAlone: true, at: .zero)
        turn.others(play: false, at: .zero)
        turn.hear(isLoud: true, at: .seconds(3))
        _ = turn.tick(at: .seconds(3)) // no answer for 3 s: unknown
        #expect(turn.isShared)
        _ = turn.hear(Transcript("delete the file"), at: .seconds(3))
        turn.others(play: false, at: .milliseconds(3_500)) // the video has just ended
        #expect(!turn.hear(Transcript("Delete the file.", isFinal: true), at: .seconds(5)).contains(.instruct("Delete the file.")))
    }
}
