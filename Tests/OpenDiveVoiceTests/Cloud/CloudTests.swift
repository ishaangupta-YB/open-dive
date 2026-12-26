import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveVoice
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A service that answers as recorded, and remembers what it was sent.
final class FakeService: Sendable {
    let requests = Mutex<[URLRequest]>([]), lines = Mutex<[FakeWire]>([])
    let answer: @Sendable (URLRequest) async throws -> (Data, Int), script: [String]

    init(script: [String] = [], _ answer: @escaping @Sendable (URLRequest) async throws -> (Data, Int) = { _ in (Data(), 500) }) { (self.script, self.answer) = (script, answer) }
    convenience init(text: String) { self.init { _ in (Data(#"{"text":"\#(text)","segments":[],"language":"en","durationInSeconds":2.1,"warnings":[]}"#.utf8), 200) } }

    var gateway: Gateway {
        Gateway(web: { r in self.requests.withLock { $0.append(r) }; let (body, status) = try await self.answer(r); return (body, status) },
                dial: { r in self.requests.withLock { $0.append(r) }; let w = FakeWire(self.script); self.lines.withLock { $0.append(w) }; return w })
    }
    var count: Int { requests.withLock { $0.count } }
    func body(_ i: Int = 0) -> [String: Any] { (try? JSONSerialization.jsonObject(with: requests.withLock { $0[i].httpBody ?? Data() }) as? [String: Any]) ?? [:] }
}

final class FakeWire: Wire {
    let sent = Mutex<[String]>([]), isClosed = Mutex(false)
    private let left: Mutex<[String]>
    init(_ script: [String]) { left = Mutex(script) }
    func send(_ text: String) async throws { sent.withLock { $0.append(text) } }
    /// Says nothing before it has been asked.
    func receive() async throws -> String {
        while !sent.withLock({ $0.contains { $0.contains("response-create") } }) { try await Task.sleep(for: .milliseconds(1)) }
        guard let next = left.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) else { try await Task.sleep(for: .seconds(3_600)); return "" }
        return next
    }
    func close() { isClosed.withLock { $0 = true } }
    var kinds: [String] { sent.withLock { $0.compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any])?["type"] as? String } } }
}

/// This Mac's own ears.
struct OwnEars: Transcriber {
    var partials: [String] = [], last = "", error: VoiceProblem?
    func transcribe(_ sound: AsyncStream<Sound>) -> AsyncThrowingStream<Transcript, any Error> {
        AsyncThrowingStream { out in
            for p in partials { out.yield(Transcript(p)) }
            Task { for await _ in sound {}; if let error { out.finish(throwing: error) } else { out.yield(Transcript(last, isFinal: true)); out.finish() } }
        }
    }
}

@Suite(.timeLimit(.minutes(1))) struct CloudTests {
    static func choice(hears: String? = nil, talks: String? = nil, speaks: String? = nil, isAloud: Bool = false) -> CloudChoice {
        CloudChoice(voice: .init(provider: Gateway.provider, hears: hears, talks: talks, speaks: speaks), key: "secret-key", isAloud: isAloud)
    }
    static let voice = Sound(samples: (0..<1_600).map { sin(Float($0) * 0.2) * 0.3 })
    // On a line of its own: Swift 6.4 gives two closures of one `static let` the same body.
    static let room = Sound(samples: (0..<1_600).map { sin(Float($0) * 0.2) * 0.0004 })

    static func hear(_ ears: CloudEars, _ sounds: [Sound] = [room, voice, voice, room]) async throws -> [Transcript] {
        let (stream, feed) = AsyncStream.makeStream(of: Sound.self)
        for s in sounds { feed.yield(s) }
        feed.finish()
        var all: [Transcript] = []
        for try await t in ears.transcribe(stream) { all.append(t) }
        return all
    }

    // MARK: Nothing without a yes

    /// S-29: without their agreement no sound leaves the Mac, whatever else is set.
    @Test func withoutAYesNothingIsSent() async throws {
        let service = FakeService(text: "Sent."), own = OwnEars(partials: ["open"], last: "Open Notes.")
        for choice in [nil, Self.choice(speaks: "a/b")] {
            let ears = CloudEars(own, gateway: service.gateway) { choice }
            #expect(try await Self.hear(ears) == [Transcript("open"), Transcript("Open Notes.", isFinal: true)])
        }
        let voice = ScriptedVoice()
        let mouth = CloudMouth(voice, gateway: service.gateway) { Self.choice(hears: "a/b") }
        let speaking = Task { await mouth.speak("Done.") }
        while voice.spoken.isEmpty { await Task.yield() }
        voice.endSpeech()
        await speaking.value
        #expect(voice.spoken == ["Done."] && service.count == 0)
    }

    @Test func aChoiceNeedsAYesAProviderAndAKey() {
        var p = Preferences()
        #expect(CloudChoice(p, key: "k") == nil)
        p.cloudVoice = .init(provider: "somebody else", hears: "a/b")
        #expect(CloudChoice(p, key: "k") == nil)
        p.cloudVoice = .init(provider: Gateway.provider, speaks: "a/b")
        #expect(CloudChoice(p, key: nil) == nil && CloudChoice(p, key: "") == nil)
        #expect(CloudChoice(p, key: "k")?.hearsElsewhere == false && CloudChoice(p, key: "k")?.isAloud == false)
        p.cloudVoice?.hears = "a/b"
        p.replies = .updates
        #expect(CloudChoice(p, key: "k")?.hearsElsewhere == true && CloudChoice(p, key: "k")?.isAloud == true)
    }

    @Test func aSilentRoomIsNobodysBusiness() async throws {
        for choice in [Self.choice(hears: "a/b"), Self.choice(talks: "a/b")] {
            let service = FakeService(text: "Thank you for watching.")
            let ears = CloudEars(OwnEars(), gateway: service.gateway) { choice }
            #expect(try await Self.hear(ears, Array(repeating: Self.room, count: 40)) == [Transcript("", isFinal: true)])
            #expect(service.count == 0)
        }
    }

    // MARK: Text from a service

    @Test func theServiceHasTheLastWordAndThisMacTheFirst() async throws {
        let service = FakeService(text: "<|speaker:0|> Rename the folder to Holiday Pictures."), own = OwnEars(partials: ["rename", "rename the folder"], last: "rename the folder to holiday pictures")
        let ears = CloudEars(own, gateway: service.gateway) { Self.choice(hears: "microsoft/mai-transcribe-2") }
        let all = try await Self.hear(ears)
        #expect(Array(all.prefix(2)) == [Transcript("rename"), Transcript("rename the folder")] && all.last == Transcript("Rename the folder to Holiday Pictures.", isFinal: true) && all.count { $0.isFinal } == 1)
        #expect(ears.problem == nil && service.count == 1)
        let request = service.requests.withLock { $0[0] }
        #expect(request.url?.absoluteString == "https://ai-gateway.vercel.sh/v4/ai/transcription-model" && request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "ai-model-id") == "microsoft/mai-transcribe-2" && request.value(forHTTPHeaderField: "Authorization") == "Bearer secret-key")
        #expect(request.value(forHTTPHeaderField: "ai-transcription-model-specification-version") == "4")
        let file = try #require((service.body()["audio"] as? String).flatMap { Data(base64Encoded: $0) })
        #expect(file.prefix(4) == Data("RIFF".utf8) && file.count == 44 + 4 * 1_600 * 2, "one channel, 16 bit, 16 kHz")
    }

    /// The person has said it once. A network must not cost them the sentence, nor make them wait for long.
    @Test func whenTheServiceFailsThisMacsWordsCount() async throws {
        let answers: [@Sendable (URLRequest) async throws -> (Data, Int)] = [
            { _ in (Data(#"{"error":{"message":"no such key secret-key"}}"#.utf8), 401) }, { _ in (Data("nonsense".utf8), 200) }, { _ in throw URLError(.notConnectedToInternet) },
            { _ in try await Task.sleep(for: .seconds(3_600)); return (Data(), 200) }, { _ in (Data(#"{"text":""}"#.utf8), 200) },
        ]
        for (n, answer) in answers.enumerated() {
            let ears = CloudEars(OwnEars(last: "Open Notes."), gateway: FakeService(answer).gateway, patience: .milliseconds(200)) { Self.choice(hears: "a/b") }
            let began = ContinuousClock.now
            #expect(try await Self.hear(ears).last == Transcript("Open Notes.", isFinal: true), "\(n)")
            #expect(ContinuousClock.now - began < .seconds(20))
            #expect((ears.problem == nil) == (n == 4) && ears.problem?.contains("secret") != true)
        }
        // A Mac that has no ears of its own says so only when the service cannot help either.
        let deaf = OwnEars(error: .noModel(language: "Basque"))
        #expect(try await Self.hear(CloudEars(deaf, gateway: FakeService(text: "Kaixo.").gateway) { Self.choice(hears: "a/b") }).last?.text == "Kaixo.")
        await #expect(throws: VoiceProblem.noModel(language: "Basque")) { try await Self.hear(CloudEars(deaf, gateway: FakeService().gateway) { Self.choice(hears: "a/b") }) }
    }

    @Test func halfASentenceOfThisMacIsNoneEither() async throws {
        struct BreaksOff: Transcriber {
            func transcribe(_ sound: AsyncStream<Sound>) -> AsyncThrowingStream<Transcript, any Error> { AsyncThrowingStream { $0.yield(Transcript("delete the file")); $0.finish() } }
        }
        await #expect(throws: VoiceProblem.cutOff("delete the file")) { try await Self.hear(CloudEars(BreaksOff(), gateway: FakeService().gateway) { Self.choice(hears: "a/b") }) }
    }

    @Test func givingUpWaitsForNoService() async throws {
        let service = FakeService { _ in await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in }; return (Data(), 200) }
        let ears = CloudEars(OwnEars(last: "Open Notes."), gateway: service.gateway, patience: .seconds(3_600)) { Self.choice(hears: "a/b") }
        let work = Task { try await Self.hear(ears) }
        while service.count == 0 { try await Task.sleep(for: .milliseconds(1)) }
        let began = ContinuousClock.now
        work.cancel()
        _ = await work.result
        #expect(ContinuousClock.now - began < .seconds(5))
    }

    // MARK: A conversation. The lines are what gpt-realtime-mini and eleven-realtime-v1-mini sent on 2026-12-26, without "raw".

    static let started = [#"{"type":"session-created","sessionId":"sess_1"}"#, #"{"type":"session-updated"}"#, #"{"type":"audio-committed","itemId":"item_1","previousItemId":null}"#, #"{"type":"response-created","responseId":"resp_1"}"#,
                          #"{"type":"custom","rawType":"conversation.item.done"}"#, #"{"type":"output-item-added","responseId":"resp_1","itemId":"item_2"}"#]
    static func call(_ arguments: String, _ name: String = "do_on_mac") -> [String] {
        started + [#"{"type":"function-call-arguments-delta","responseId":"resp_1","itemId":"item_2","callId":"call_1","delta":"{"}"#,
                   #"{"type":"function-call-arguments-done","responseId":"resp_1","itemId":"item_2","callId":"call_1","name":"\#(name)","arguments":"\#(arguments)"}"#, #"{"type":"response-done","responseId":"resp_1","status":"completed"}"#]
    }

    @Test func theModelThatTalksHandsTheWordsOn() async throws {
        let service = FakeService(script: Self.call(#"{  \n  \"instruction\": \"Rename the folder to Holiday Pictures.\"\n}"#))
        let ears = CloudEars(OwnEars(partials: ["rename"], last: "Rename the folder to holiday pictures"), gateway: service.gateway) { Self.choice(talks: "openai/gpt-realtime-mini") }
        let all = try await Self.hear(ears)
        #expect(all.first == Transcript("rename") && all.last == Transcript("Rename the folder to Holiday Pictures.", isFinal: true) && all.count { $0.isFinal } == 1)
        let wire = service.lines.withLock { $0[0] }
        let kinds = wire.kinds
        #expect(kinds.first == "session-update" && Array(kinds.suffix(2)) == ["input-audio-commit", "response-create"])
        #expect(kinds.dropFirst().dropLast(2).allSatisfy { $0 == "input-audio-append" })
        #expect(wire.isClosed.withLock { $0 }, "it is paid for as long as it is open")
        #expect(service.requests.withLock { $0[0].url?.absoluteString } == "wss://ai-gateway.vercel.sh/v4/ai/realtime-model?ai-model-id=openai/gpt-realtime-mini")
        // Its only tool, and no way to do anything itself.
        let update = try #require(try JSONSerialization.jsonObject(with: Data(wire.sent.withLock { $0[0] }.utf8)) as? [String: Any]), config = try #require(update["config"] as? [String: Any])
        #expect((config["tools"] as? [[String: Any]])?.map { $0["name"] as? String } == ["do_on_mac"])
        #expect(config["outputModalities"] as? [String] == ["text"])
    }

    /// It happened: "No, the second one." became "Please clarify which one you mean."
    @Test func wordsThePersonDidNotSayAreNoInstruction() async throws {
        let service = FakeService(script: Self.call(#"{\"instruction\":\"Please clarify which one you mean by the second.\"}"#))
        let ears = CloudEars(OwnEars(last: "No, the second one."), gateway: service.gateway) { Self.choice(talks: "a/b") }
        #expect(try await Self.hear(ears).last == Transcript("No, the second one.", isFinal: true) && ears.problem != nil)
        #expect(CloudEars.agree("Tell Anne that I'll be late", "tell Ann that I will be late") && CloudEars.agree("Undo.", "undo"))
        #expect(!CloudEars.agree("Delete all files in the folder", "open the folder") && !CloudEars.agree("Yes", "No") && !CloudEars.agree("Undo", ""))
    }

    @Test func anAnswerIsNoInstruction() async throws {
        let said = ["You're", " welcome", "!"].map { #"{"type":"audio-transcript-delta","responseId":"resp_1","itemId":"item_2","delta":"\#($0)"}"# } + [#"{"type":"audio-delta","responseId":"resp_1","itemId":"item_2","delta":"AAABAA=="}"#, #"{"type":"response-done","responseId":"resp_1","status":"completed"}"#]
        let service = FakeService(script: Self.started + said)
        let ears = CloudEars(OwnEars(last: "Thank you, that was great."), gateway: service.gateway) { Self.choice(talks: "a/b", isAloud: true) }
        let last = try #require(try await Self.hear(ears).last)
        #expect(last.text.isEmpty && last.answer?.text == "You're welcome!" && last.answer?.sound?.count == 48 && last.answer?.heard == "Thank you, that was great.")

        // And so it reaches the person: said aloud, with nothing to do, and no complaint about words that were not heard.
        for mode in [Turn.Mode.held, .once, .open] {
            var turn = Turn()
            _ = turn.open(mode, at: .zero)
            _ = turn.hear(Transcript("thank you"), at: .seconds(1))
            turn.hear(isLoud: false, at: .seconds(3))
            _ = mode == .held ? turn.release(at: .seconds(2)) : turn.tick(at: .seconds(4))
            #expect(turn.hear(last, at: .seconds(5)) == [.answer(last.answer!)] + (mode == .open ? [.listen] : [.close(nil)]))
        }
        // Nor from a video, and not after "stop".
        var video = Turn()
        _ = video.open(.open, isAlone: false, at: .zero)
        #expect(video.hear(last, at: .seconds(1)) == [.listen])
    }

    /// It happened: "Cancel that." was answered with "Got it, I'll cancel that", and nothing was cancelled.
    @Test func noAnswerStandsInForAnOrder() {
        func then(_ heard: String, works: Bool) -> [Turn.Effect] {
            var turn = Turn()
            _ = turn.open(.held, at: .zero)
            turn.work(works, at: .zero)
            _ = turn.release(at: .seconds(1))
            return turn.hear(Transcript("", isFinal: true, answer: .init(text: "Got it, I'll cancel that.", heard: heard)), at: .seconds(2))
        }
        for order in ["Cancel that.", "Please cancel it", "Wait, not yet.", "Undo that"] { #expect(then(order, works: false) == [.instruct(order), .close(nil)]) }
        #expect(then("Stop.", works: true) == [.control(.stop), .close(nil)])
        #expect(then("Not that button, the blue one.", works: true) == [.instruct("Not that button, the blue one."), .close(nil)])
        #expect(then("Thank you", works: false) == [.answer(.init(text: "Got it, I'll cancel that.", heard: "Thank you")), .close(nil)])
    }

    @Test func aLineThatBreaksLosesNothing() async throws {
        let scripts = [["nonsense"], [#"{"type":"error","message":"overloaded"}"#], Self.call(#"{\"instruction\":\"x\"}"#, "delete_everything"), Self.call("{}"), Self.started, [#"{"type":"response-done","responseId":"r","status":"failed"}"#]]
        for script in scripts {
            let ears = CloudEars(OwnEars(last: "Open Notes."), gateway: FakeService(script: script).gateway, patience: .milliseconds(300)) { Self.choice(talks: "a/b") }
            #expect(try await Self.hear(ears).last == Transcript("Open Notes.", isFinal: true), "\(script)")
        }
    }

    // MARK: Speaking

    /// Plays what it is given, if it can.
    final class Player: Speaker {
        let canPlay: Bool, log = Mutex<[String]>([])
        init(canPlay: Bool = true) { self.canPlay = canPlay }
        func speak(_ text: String) async { log.withLock { $0.append("said \(text)") } }
        func play(_ sound: Data) async -> Bool { log.withLock { $0.append("played \(sound.count)") }; return canPlay }
    }

    @Test func repliesComeFromTheServiceOrElseFromThisMac() async {
        let good = FakeService { _ in (Data(#"{"audio":"SUQzBAAA","warnings":[]}"#.utf8), 200) }
        for (service, player, log) in [(good, Player(), ["played 6"]), (good, Player(canPlay: false), ["played 6", "said Done."]), (FakeService(), Player(), ["said Done."]), (FakeService { _ in (Data(#"{"audio":""}"#.utf8), 200) }, Player(), ["said Done."])] {
            await CloudMouth(player, gateway: service.gateway, patience: .seconds(5)) { Self.choice(speaks: "elevenlabs/eleven-flash-v2.5") }.speak("Done.")
            #expect(player.log.withLock { $0 } == log)
        }
        #expect(good.body()["text"] as? String == "Done." && good.body()["voice"] as? String == Gateway.voices["elevenlabs/"])
    }

    /// Whoever cuts it off hears nothing any more, also not this Mac's voice instead.
    @Test func aReplyThatIsCutOffStaysSilent() async {
        let service = FakeService { _ in try await Task.sleep(for: .seconds(3_600)); return (Data(), 200) }, player = Player()
        let speaking = Task { await CloudMouth(player, gateway: service.gateway, patience: .seconds(3_600)) { Self.choice(speaks: "a/b") }.speak("Done.") }
        while service.count == 0 { try? await Task.sleep(for: .milliseconds(1)) }
        speaking.cancel()
        await speaking.value
        #expect(player.log.withLock { $0.isEmpty })
    }

    // MARK: Sound

    @Test(arguments: [(48_000.0, 16_000.0), (44_100, 16_000), (16_000, 24_000), (22_050, 24_000), (16_000, 16_000)]) func soundKeepsLengthAndPitch(old: Double, new: Double) {
        let sounds = (0..<50).map { piece in Sound(samples: (0..<960).map { sin(Float(Double(piece * 960 + $0) * 2 * .pi * 440 / old)) * 0.5 }, rate: old) }
        let out = Wave.samples(sounds, rate: new), seconds = 48_000 / old
        #expect(abs(Double(out.count) - seconds * new) <= 1)
        let waves = zip(out, out.dropFirst()).count { $0 < 0 && $1 >= 0 }
        #expect(abs(Double(waves) - seconds * 440) <= 2)
        #expect(abs((out.max() ?? 0) - 0.5) < 0.03)
        #expect(Wave.pcm([0, 1, -1, 2, .nan]) == Data([0, 0, 0xFF, 0x7F, 0x01, 0x80, 0xFF, 0x7F, 0, 0]))
    }

    /// A tone that 16 kHz cannot carry would come back as another one.
    @Test func whatDoesNotFitIsNotHeardAsSomethingElse() {
        let high = Sound(samples: (0..<48_000).map { sin(Float(Double($0) * 2 * .pi * 14_000 / 48_000)) * 0.5 }, rate: 48_000)
        #expect((Wave.samples([high], rate: 16_000).max() ?? 1) < 0.15)
    }
}
