import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import Testing
@testable import OpenDiveSession

/// The answer only grows, holds no remark and is not asked for twice.
@Suite(.timeLimit(.minutes(1))) struct AnswerTests {
    static let long = "## What is in the folder\n\nThere are **three** kinds of files.\n\n" + (1...40).map { "- File \($0) is `report-\($0).pdf`, and nobody has opened it this year." }.joined(separator: "\n")

    static func pieces(_ text: String) -> [ModelEvent] { stride(from: 0, to: text.count, by: 7).map { .text(String(text.dropFirst($0).prefix(7))) } }

    @Test func aTaskOfTwentySteps() async {
        let steps: [ScriptedModel.Turn] = (1...20).map { n in { h in [.text("Now I press "), .text("button \(n)."), .action(.click(h.find("Next \(n)")))] } }
        let bench = Bench(steps + [{ _ in Self.pieces(Self.long) }], items: (1...21).map { .init("Button", "Next \($0)", frame: Rect(x: Double($0) * 10, y: 0, width: 9, height: 9)) }) { $0.maxSteps = 60 }
        for n in 1...20 { await bench.desk.when(click: "Next \(n)") { $0.items.append(.init("StaticText", "Page \(n)")) } }
        let end = await bench.run("what is in the folder?")
        let states = bench.shelf.states.withLock { $0 }, answers = states.map(\.reply.answer)
        // From one state to the next words are only added, until the end.
        #expect(zip(answers, answers.dropFirst()).allSatisfy { $1.hasPrefix($0) })
        #expect(Set(answers).count > 20, "it was shown while it arrived")
        #expect(!answers.contains { $0.contains("Now I press") })
        #expect(end.reply == Reply(answer: Self.long, remarks: (1...20).map { "Now I press button \($0)." }) && end.steps == 20)
        #expect(end.ending == .completed(Self.long) && end.reply.notice == nil)
    }

    @Test func anAnswerInWordsCostsOneTurn() async {
        for answer in ["It is Tuesday.", Self.long] {
            let bench = Bench(), model = bench.model([{ _ in Self.pieces(answer) }, finish("said again, in other words")])
            let end = await bench.run("what day is it?")
            #expect(model.calls.count == 1 && end.ending == .completed(answer) && end.reply == Reply(answer: answer))
        }
    }

    /// A promise is no answer.
    @Test func whoOnlySaysWhatComesNextIsToldToDoIt() async {
        let bench = Bench([], items: LiveSessionTests.page)
        let model = bench.model([{ _ in [.text("Sure. I’ll open the next page now.")] }, { h in [.action(.click(h.find("Next"))), .finished(summary: "It is open.")] }])
        await bench.desk.when(click: "Next") { $0.items[2].label = "Page 2" }
        let end = await bench.run("open the next page")
        #expect(end.ending == .completed("It is open.") && end.reply == Reply(answer: "It is open.", remarks: ["Sure. I’ll open the next page now."]))
        #expect(model.calls[1].notes.last?.contains("called no tool") == true)
        // Said twice, it is what it has to say.
        let stubborn = Bench(Array(repeating: { _ in [.text("Let me look.")] }, count: 9))
        #expect(await stubborn.run("x").ending == .completed("Let me look."))
    }

    /// The words of an answer are held against what was seen, as those of `finish` are.
    @Test func whatNobodySawIsNotShownAsAnAnswer() async {
        let claim = "I typed the whole letter into the document. " + String(repeating: "It is very good. ", count: 30)
        let bench = Bench(), model = bench.model([{ _ in Self.pieces(claim) }, finish("Nothing was written. I cannot find the document.")])
        let end = await bench.run("write the letter")
        #expect(end.reply.answer == "Nothing was written. I cannot find the document." && model.calls.count == 2)
        #expect(!bench.shelf.states.withLock { $0 }.contains { $0.reply.answer.contains("typed") })
    }

    /// After a step that worked, "not" and "written" in a page of text are no reason to ask for the page again.
    @Test func aLongAnswerAfterAStepIsAcceptedAsItIs() async {
        let answer = "The report was written by Ann and does not name a price. " + Self.long
        let bench = Bench([], items: LiveSessionTests.page), model = bench.model([{ h in [.action(.click(h.find("Next")))] }, { _ in Self.pieces(answer) }])
        await bench.desk.when(click: "Next") { $0.items[2].label = "Page 2" }
        let end = await bench.run("what is on the next page?")
        #expect(end.reply == Reply(answer: answer) && model.calls.count == 2)
    }

    /// A tool after a long text: what was read stays, and what comes is added below.
    @Test func nothingIsTakenBack() async {
        let first = String(repeating: "Here is what I found. ", count: 20)
        let bench = Bench([{ h in Self.pieces(first) + [.action(.click(h.find("Next")))] }, finish("And that is all.")], items: LiveSessionTests.page)
        await bench.desk.when(click: "Next") { $0.items[2].label = "Page 2" }
        let end = await bench.run("tell me")
        #expect(end.reply.answer == first + "\n\nAnd that is all." && end.reply.remarks.isEmpty)
        let answers = bench.shelf.states.withLock { $0.map(\.reply.answer) }
        #expect(zip(answers, answers.dropFirst()).allSatisfy { $1.hasPrefix($0) })
    }

    @Test func theWholeAnswerIsInTheHistoryAfterARestart() async throws {
        let bench = Bench([finish(Self.long + "\n\nThe key is sk-abcdefgh12345678, ask ann@example.com.")])
        _ = await bench.run("what is in the folder?")
        let again = Bench(folder: bench.folder), records = await again.session.records()
        #expect(records.first?.answer == Self.long + "\n\nThe key is [hidden], ask [address].")
        // A log of an earlier version has none.
        let old = #"{"app":"","date":0,"id":"00000000-0000-0000-0000-000000000001","instruction":"x","outcome":"Done","step":"Finished"}"#
        #expect(try JSONDecoder().decode(ActionRecord.self, from: Data(old.utf8)).answer == nil)
    }

    @Test func noMarksAreReadAloud() {
        #expect(Words.aloud(.completed("## Result\n\nThere are **three** `files`.\n\n- one\n- two")) == "There are three files.")
    }
}
