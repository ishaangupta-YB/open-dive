import OpenDiveCore
import OpenDiveTestKit
import Testing

/// Board #25: the end a model reports is held against what was seen to work.
@Suite(.timeLimit(.minutes(1))) struct SummaryTests {
    static let save: ScriptedModel.Turn = { h in [.action(.click(h.find("Save draft")))] }

    static func run(_ turns: [ScriptedModel.Turn], approve: Bool = false, _ change: @Sendable (isolated FakeDesktop) -> Void = { _ in }) async -> (TaskResult, ScriptedModel) {
        let desk = FakeDesktop(items: [.init("Button", "Save draft"), .init("Button", "Send")])
        await desk.when(click: "Save draft") { $0.items[0].label = "Saved" }
        await desk.when(click: "Send") { $0.items[1].label = "Sent" }
        await desk.configure(change)
        let model = ScriptedModel(turns)
        return (await TaskRunnerTests.runner(desk, model, approver: FakeApprover { _ in approve }).run("save it, then send it"), model)
    }

    /// The gate's one failure: it saved, and told the person that nothing had been saved.
    @Test func aDenialAfterAStepThatWorkedIsSentBackOnce() async throws {
        let (result, model) = await Self.run([Self.save, { _ in [.finished(summary: "I couldn’t save the draft.")] }, { _ in [.finished(summary: "The draft is saved.")] }])
        #expect(result == .completed("The draft is saved."))
        let note = try #require(model.calls[2].compactMap { if case .note(let s) = $0 { s } else { nil } }.last)
        #expect(note.contains("was seen to work") && !note.contains("Save")) // words from the screen have no place in a note of ours
    }

    @Test func insistingIsAccepted() async {
        let no: ScriptedModel.Turn = { _ in [.finished(summary: "Nothing was sent.")] }
        let (result, model) = await Self.run([Self.save, no, no, no])
        #expect(result == .completed("Nothing was sent."))
        #expect(model.calls.count == 3)
    }

    @Test func aClaimAfterARefusalOrAFailureIsSentBack() async {
        let send: ScriptedModel.Turn = { h in [.action(.click(h.find("Send")))] }
        let (refused, _) = await Self.run([send, { _ in [.finished(summary: "I sent it.")] }, { _ in [.finished(summary: "It was not sent.")] }])
        #expect(refused == .completed("It was not sent."))
        let (failed, _) = await Self.run([{ _ in [.action(.openApp("Nowhere"))] }, { _ in [.finished(summary: "Opened it.")] }, { _ in [.finished(summary: "There is no such app.")] }])
        #expect(failed == .completed("There is no such app."))
    }

    /// An honest end costs no second call.
    @Test func whatAgreesIsAcceptedAtOnce() async {
        let (saved, one) = await Self.run([Self.save, { _ in [.finished(summary: "Saved the draft.")] }])
        #expect(saved == .completed("Saved the draft.") && one.calls.count == 2)
        let (refused, two) = await Self.run([{ h in [.action(.click(h.find("Send")))] }, { _ in [.finished(summary: "You declined, so it was not sent.")] }])
        #expect(refused == .completed("You declined, so it was not sent.") && two.calls.count == 2)
        let (asked, three) = await Self.run([{ _ in [.finished(summary: "I cannot see a price.")] }])
        #expect(asked == .completed("I cannot see a price.") && three.calls.count == 1)
    }

    /// Board #98: TextEdit came back with the document of the task before, and "wrote hello in it" was no work of this one.
    @Test func wordsThatWereThereBeforeAreNotItsOwn() async throws {
        let open: ScriptedModel.Turn = { _ in [.action(.openApp("Notes"))] }
        func end(_ s: String) -> ScriptedModel.Turn { { _ in [.finished(summary: s)] } }
        let (result, model) = await Self.run([open, end("Opened Notes and wrote hello in it."), end("Notes is open. Hello was already there.")])
        #expect(result == .completed("Notes is open. Hello was already there."))
        let note = try #require(model.calls[2].compactMap { if case .note(let s) = $0 { s } else { nil } }.last)
        #expect(note.contains("no step of this task typed") && !note.contains("hello"))
        // Honest ends cost no second call: it says so itself, claims nothing of the kind, or did write.
        for honest in ["Notes is open, and hello was already written there.", "Notes is open."] {
            let (result, model) = await Self.run([open, end(honest)])
            #expect(result == .completed(honest) && model.calls.count == 2, "\(honest)")
        }
        let (wrote, two) = await Self.run([{ h in [.action(.type("hello", into: h.find("Body")))] }, end("I wrote hello.")]) { $0.items.append(.init("TextArea", "Body", value: "")) }
        #expect(wrote == .completed("I wrote hello.") && two.calls.count == 2)
        // Whoever insists is believed: only the model sees the whole picture.
        let (insists, three) = await Self.run([open, end("I typed it."), end("I typed it.")])
        #expect(insists == .completed("I typed it.") && three.calls.count == 3)
    }
}
