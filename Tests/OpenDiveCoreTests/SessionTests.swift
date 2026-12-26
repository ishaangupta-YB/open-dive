import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Testing

@MainActor @Suite struct SessionTests {
    private func wait(_ what: String, until done: () -> Bool) async throws {
        for _ in 0..<400 { if done() { return }; try await Task.sleep(for: .milliseconds(5)) }
        Issue.record("never happened: \(what)")
    }

    @Test func windowsSeeEveryStateAndCommandsArriveInOrder() async throws {
        let engine = ScriptedSession { command, state in if case .submit(let text) = command { state.phase = .working; state.instruction = text } }
        let session = Session(engine)
        session.send(.submit("one"))
        session.send(.enqueue("two"))
        session.send(.pause)
        try await wait("three commands") { engine.commands.count == 3 }
        #expect(engine.commands == [.submit("one"), .enqueue("two"), .pause])
        try await wait("the new state") { session.state.instruction == "one" }
        for (name, state) in SessionState.examples {
            engine.show(state)
            try await wait(name) { session.state == state }
        }
    }

    /// An engine that is stuck in a command must still hear a stop.
    @Test func stopOvertakesACommandThatHangs() async throws {
        actor Stuck: SessionEngine {
            private(set) var isStopped = false
            func states() async -> AsyncStream<SessionState> { AsyncStream { _ in } }
            func send(_ command: SessionCommand) async { if command == .stop { isStopped = true } else { try? await Task.sleep(for: .seconds(60)) } }
        }
        let engine = Stuck(), session = Session(engine)
        session.send(.submit("hang"))
        try await Task.sleep(for: .milliseconds(20))
        session.send(.stop)
        for _ in 0..<200 where await !engine.isStopped { try await Task.sleep(for: .milliseconds(5)) }
        #expect(await engine.isStopped)
    }

    @Test func examplesCoverEveryPhaseOnce() {
        let examples = SessionState.examples
        #expect(Set(examples.map(\.name)).count == examples.count)
        for state in examples.map(\.state) {
            #expect((state.phase == .review) == (state.question != nil))
            #expect(state.hasTask || state.instruction == nil)
            #expect(state.phase != .listening || (state.hearing != nil) != (state.understanding != nil), "the microphone is open, or the last word is awaited")
            #expect(state.hearing == nil || state.input == .voice)
        }
    }

    @Test func preferencesSurviveAnUpdateAndOnlyConsentOpensTheScreen() throws {
        var p = Preferences()
        #expect(!p.allows(provider: "openrouter"))
        p.consent = .init(provider: "openrouter", date: Date(timeIntervalSince1970: 1))
        #expect(p.allows(provider: "openrouter") && !p.allows(provider: "openai"))
        p.strongerModel = nil
        p.maxTaskDollars = nil
        p.shortcut = .init(key: .character("j"), modifiers: [.command, .shift])
        let data = try JSONEncoder().encode(p)
        #expect(try JSONDecoder().decode(Preferences.self, from: data) == p, "nil must stay nil, not turn back into the default")
        // An older version wrote less, and a newer one writes things we do not know.
        let other = try JSONDecoder().decode(Preferences.self, from: Data(#"{"pace":"warp","instructions":"be brief","unknown":1}"#.utf8))
        #expect(other.instructions == "be brief" && other.pace == .balanced && other.maxTaskDollars == Preferences().maxTaskDollars && other.consent == nil)
    }

    /// Whoever agreed before there was voice has not agreed to it.
    @Test func voiceNeedsAYesOfItsOwn() throws {
        var p = Preferences()
        p.consent = .init(provider: "openrouter")
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(p)) as? [String: Any])
        object["voiceConsent"] = nil
        object["replies"] = nil
        let old = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(old.allows(provider: "openrouter") && old.voiceConsent == nil && old.replies == .off && old.cloudVoice == nil)
        // The switch it once was.
        object["speaksReplies"] = true
        #expect(try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: object)).replies == .updates)
        (p.voiceConsent, p.replies, p.cloudVoice) = (Date(timeIntervalSince1970: 5), .full, .init(provider: "vercel", date: Date(timeIntervalSince1970: 7), hears: "a/b"))
        #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(p)) == p)
    }

    @Test func theStoreKeepsWhatWasChosen() {
        let name = "opendive-tests-\(UUID().uuidString)", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        PreferenceStore(defaults).value.pace = .fast
        #expect(PreferenceStore(defaults).value.pace == .fast)
    }
}
