import OpenDiveTestKit
import Testing
@testable import OpenDiveCore

@Suite struct CardTests {
    static func ended(_ answer: String, _ ending: TaskResult? = nil) -> CardContent {
        var s = SessionState()
        (s.ending, s.reply) = (ending ?? .completed(answer), Reply(answer: answer))
        return CardContent(s, activity: "")!
    }

    @Test func aLongAnswerStaysUntilItIsClosed() {
        let start = ContinuousClock.now, long = Self.ended(String(repeating: "word ", count: 300)), short = Self.ended("Done. The timer runs.")
        var t = CardTimer()
        do { let shown = t.show(long, at: start); #expect(shown == long) }
        do { let shown = t.show(long, at: start + .seconds(3600)); #expect(shown == long && t.next(after: start) == nil) }
        t.dismiss()
        do { let shown = t.show(long, at: start); #expect(shown == nil) }
        let working = CardContent(activity: "Writing in Mail", isOpen: true)
        do { let shown = t.show(working, at: start); #expect(shown == working, "the next task") }
        do { let shown = t.show(short, at: start); #expect(shown == short) }
        do { let shown = t.show(short, isRead: true, at: start + .seconds(60)); #expect(shown == short, "somebody is reading") }
        do { let shown = t.show(short, at: start + .seconds(60)); #expect(shown == nil) }
    }

    /// S-18.
    @Test func besideOurQuestionNothingIsSaid() {
        for (name, example) in SessionState.examples where name.hasPrefix("review") {
            var s = example
            s.reply = Reply(answer: "Press Allow", isComplete: false)
            #expect(CardContent(s, activity: "x") == nil, "\(name)")
        }
    }

    @Test func remarksAreNotTheAnswer() {
        var s = SessionState()
        s.phase = .working
        s.reply.remark("I open Mail.")
        #expect(CardContent(s, activity: "Opening Mail") == CardContent(activity: "Opening Mail", isOpen: true))
        s.phase = .idle
        s.ending = .stopped
        #expect(CardContent(s, activity: "") == nil)
    }
}
