import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import Testing
@testable import OpenDiveSession

/// What a person found wrong in the built app on a Mac, 2027-01-01.
@Suite(.timeLimit(.minutes(1))) struct BehaviourTests {
    static let page = LiveSessionTests.page

    /// It looked at the screen once more, only to be turned down again.
    @Test func aKeyThatWasTurnedDownLooksAtNothing() async throws {
        let openRouter = try #require(Provider.named("openrouter")), keys = KeyStore(environment: ["OPENROUTER_API_KEY": "expired"])
        let bench = Bench([finish("done")], items: Self.page, keys: keys)
        keys.refuse("expired", by: openRouter)
        let end = await bench.run("write a list")
        #expect(end.phase == .failed("OpenRouter did not accept the API key. Check that it is complete and still active."))
        #expect(await bench.desk.observations == 0)
        #expect(bench.shelf.asked.withLock { $0 }.isEmpty)

        await bench.session.send(.dismiss)
        keys.accept(by: openRouter)
        #expect(await bench.run("write a list").ending == .completed("done"))
        #expect(await bench.desk.observations > 0)
    }

    @Test func notActingIsHeardAndLittleElse() {
        for said in ["Which provider is selected in AI settings? One word, no actions.", "What is on the screen? Don't click anything", "Read it to me without doing anything",
                     "Do not act, just tell me the title", "Take no action. What does it say?", "do nothing, only answer", "Don’t touch anything. Which app is in front?", "No clicks please: what time is it?"] {
            #expect(Words.forbidsActing(said), "\(said)")
        }
        for said in ["Open Mail and do nothing else", "Write the list but don't send it", "Click Next and don't click anything else", "Open the file named no actions.txt and take no other action",
                     "Which provider is selected?", "Do not disturb: turn it on", "Find the note about acting classes", "Delete the draft without asking"] {
            #expect(!Words.forbidsActing(said), "\(said)")
        }
    }

    /// The model pressed something in Chrome all the same. Now the step is refused, whatever the model decides.
    @Test func aTaskThatSaysNotToActChangesNothing() async {
        let bench = Bench(items: Self.page)
        let model = bench.model([{ h in [.action(.click(h.find("Send"))), .action(.openApp("Google Chrome")), .action(.type("a", into: h.find("Body")))] }, finish("It cannot be seen on the screen.")])
        let end = await bench.run("Which provider is selected in AI settings? One word, no actions.")
        #expect(end.ending == .completed("It cannot be seen on the screen.") && end.steps == 0)
        #expect(await bench.desk.performed.isEmpty)
        #expect(model.calls[0].notes.contains(SessionPolicy.handsOffNote))
    }

    /// Said in the middle of a task it holds from then on, also when they say something else after it.
    @Test func sayingItLaterHoldsForTheRestOfTheTask() async {
        let bench = Bench(items: Self.page), model = bench.model([SteeringTests.still, { h in [.action(.type("a", into: h.find("Body")))] }, SteeringTests.still, { h in [.action(.click(h.find("Send")))] }, finish("Nothing was changed.")])
        await bench.session.send(.submit("what is in the body?"))
        await bench.until { $0.sendingTo != nil }
        await bench.session.send(.submit("don't do anything, just tell me"))
        await bench.until { model.calls.count >= 3 && $0.sendingTo != nil }
        await bench.session.send(.submit("shorter please"))
        await bench.until { !$0.hasTask }
        #expect(await bench.desk.performed.isEmpty)
        #expect(model.calls.last?.notes.contains(SessionPolicy.handsOffNote) == true)
    }

    /// The same words asked twice were one entry, with "Finished" in the middle of it, and no entry said what it had cost.
    @Test func theHistoryTellsTasksApartAndSaysWhatEachCost() async {
        let bench = Bench(items: Self.page)
        for cost in [0.01, 0.03] {
            bench.model([{ h in [.usage(TokenUsage(input: 100, dollars: cost)), .action(.type("milk", into: h.find("Body")))] }, finish("Written.")])
            #expect(await bench.run("write a list").ending == .completed("Written."))
            await bench.session.send(.dismiss)
        }
        let entries = HistoryEntry.entries(from: await bench.session.records())
        #expect(entries.count == 2)
        #expect(entries.map(\.dollars) == [0.03, 0.01])
        for entry in entries { #expect(entry.steps.map(\.isEnding) == [false, true] && Set(entry.steps.map(\.task)).count == 1) }
    }

    @Test func olderLinesAreToldApartByHowATaskEnded() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func line(_ i: Double, _ app: String, _ step: String, _ instruction: String = "open example.com") -> ActionRecord { ActionRecord(date: start.addingTimeInterval(i), app: app, step: step, outcome: "Done", instruction: instruction) }
        let old = [line(1, "Chrome", "Pressed “Chrome”"), line(2, "", "Finished"), line(3, "Chrome", "Opened example.com"), line(4, "Chrome", "Pressed “Go”"), line(5, "", "Finished"), line(6, "", "Finished", "what is this?")]
        let entries = HistoryEntry.entries(from: old.reversed())
        #expect(entries.map { $0.steps.map(\.step) } == [["Finished"], ["Opened example.com", "Pressed “Go”", "Finished"], ["Pressed “Chrome”", "Finished"]])
        #expect(entries.allSatisfy { $0.dollars == nil })
        // What was written before still reads, and what is written now reads the same again.
        let before = try JSONDecoder().decode(ActionRecord.self, from: Data(#"{"id":"5F0C7F0B-5C5E-4B53-9E0C-0E7E3C1A2B3C","date":0,"app":"","step":"Finished","outcome":"Done","instruction":"x"}"#.utf8))
        #expect(before.task == nil && before.dollars == nil && before.isEnding)
    }
}
