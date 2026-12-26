import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveSession
import OpenDiveTestKit
import Testing
@testable import OpenDiveApp

/// While somebody speaks there is a small sign and nothing to read.
@MainActor @Suite struct SignTests {
    private func model(_ look: Preferences.VoiceLook = .small) -> (BarModel, ScriptedSession) {
        let engine = ScriptedSession { _, _ in }, store = PreferenceStore(UserDefaults(suiteName: "sign-\(UUID().uuidString)")!)
        (store.value.voiceLook, store.value.voiceConsent) = (look, .now)
        return (BarModel(AppContext(session: Session(engine), preferences: store, keys: KeyStore())), engine)
    }
    private func state(_ change: (inout SessionState) -> Void) -> SessionState { var s = SessionState(); change(&s); return s }

    @Test func oneWordForEachState() {
        func word(_ change: (inout SessionState) -> Void) -> String { SignWord(state(change)).word }
        #expect(word { _ in } == "Ready")
        #expect(word { $0.input = .voice } == "One moment")
        #expect(word { ($0.input, $0.phase, $0.hearing) = (.voice, .listening, .init(text: "delete everything", level: 0.5, mode: .held)) } == "Listening", "and never what was heard")
        #expect(word { ($0.input, $0.phase, $0.understanding) = (.voice, .listening, "open") } == "Thinking")
        #expect(word { ($0.phase, $0.steps) = (.working, 2) } == "Working")
        #expect(word { ($0.phase, $0.steps, $0.hearing) = (.working, 2, .init(mode: .held)) } == "Listening")
        #expect(word { $0.ending = .completed("done") } == "Done")
        #expect(word { $0.phase = .review } == "Needs your OK")
        #expect(word { $0.voiceProblem = .nothingHeard } == "Heard nothing")
    }

    @Test func speakingShrinksTheBarAndAClickOpensIt() {
        let (model, _) = model()
        model.form = .full
        model.listenWithKey()
        #expect(model.form == .small && model.isQuiet && model.shown == .small)
        model.open()
        #expect(model.form == .full && !model.isQuiet)
        let (bar, _) = self.model(.bar)
        bar.listenWithKey()
        #expect(bar.form == .full)
        let (hidden, _) = self.model(.hidden)
        hidden.listenWithKey()
        #expect(hidden.shown == .hidden)
    }

    /// What needs words or a button opens the bar, whatever they chose.
    @Test(arguments: Preferences.VoiceLook.allCases) func aProblemIsNeverHidden(look: Preferences.VoiceLook) {
        let (model, _) = model(look)
        model.listenWithKey()
        model.note(state { $0.voiceProblem = .microphoneOff })
        #expect(model.shown == .full)
        let (other, _) = self.model(look)
        other.listenWithKey()
        other.note(state { $0.phase = .failed("No key") })
        #expect(other.shown == .full)
    }

    @Test func theSignLeavesByItself() async throws {
        let (model, _) = model()
        model.listenWithKey()
        model.note(state { ($0.input, $0.phase, $0.hearing) = (.voice, .listening, .init(mode: .held)) })
        model.note(state { _ in }) // nothing was said
        #expect(model.form == .small)
        model.keyCameUp()
        #expect(model.form == .small, "what was said may begin in a moment")
        for _ in 0..<300 where model.form != .hidden { try await Task.sleep(for: .milliseconds(10)) }
        #expect(model.form == .hidden && !model.isQuiet)
        // A task that begins in time keeps it.
        model.listenWithKey()
        model.keyCameUp()
        try await Task.sleep(for: .milliseconds(100))
        model.note(state { ($0.phase, $0.instruction) = (.working, "open Notes") })
        try await Task.sleep(for: .milliseconds(700))
        #expect(model.form == .small)
    }
}
