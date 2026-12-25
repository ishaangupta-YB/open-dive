import OpenDiveTestKit
import Testing
@testable import OpenDiveCore

@Suite struct OverlayContentTests {
    static func state(_ phase: SessionState.Phase) -> SessionState {
        var s = SessionState()
        s.phase = phase
        s.reply = "Hello"
        s.color = .red
        s.cursor = .init(at: Point(x: 1, y: 2), gesture: .press, step: 3)
        s.marks = [Mark(id: 1, shape: .badge, text: "1 : 0")]
        return s
    }

    @Test func aWorkingSessionShowsEverything() {
        let c = OverlayContent(Self.state(.working))
        #expect(c.marks.count == 1 && c.reply == .init(text: "Hello", color: .red) && c.cursor?.step == 3 && !c.isWaiting)
        #expect(OverlayContent(Self.state(.paused(.takeover))).isWaiting)
    }

    /// S-18: what a model says or draws must not stand beside our question.
    @Test func aQuestionStandsAlone() {
        for (name, example) in SessionState.examples where name.hasPrefix("review") {
            var s = Self.state(.review)
            s.question = example.question
            for phase in [SessionState.Phase.review, .working] {
                s.phase = phase
                #expect(OverlayContent(s).marks == [] && OverlayContent(s).reply == nil, "\(name)")
            }
        }
    }

    @Test func theCursorGoesWithTheTaskAndMarksStay() {
        let idle = OverlayContent(Self.state(.idle))
        #expect(idle.cursor == nil && idle.marks.count == 1 && idle.reply == nil)
        var done = Self.state(.idle)
        done.ending = .completed("Hello")
        #expect(OverlayContent(done).reply != nil)
        #expect(OverlayContent(SessionState()).isEmpty)
    }

    @Test func aReplyLeavesWhenItHasBeenRead() {
        let start = ContinuousClock.now, read = MarkTracker.readingTime("One")
        var t = ReplyTimer()
        func reply(_ text: String) -> OverlayLayout.Reply { .init(text: text, color: .blue) }
        do { let shown = t.show(reply("One"), at: start); #expect(shown != nil && t.next(after: start) == start + read) }
        do { let shown = t.show(reply("One"), at: start + read); #expect(shown == nil && t.next(after: start + read) == nil) }
        do { let shown = t.show(reply("One two"), at: start + read); #expect(shown != nil, "it went on") }
        t.dismiss()
        do { let shown = t.show(reply("One two three"), at: start + read); #expect(shown == nil && t.next(after: start) == nil) }
        do { let shown = t.show(reply("Something else"), at: start + read); #expect(shown != nil) }
        t.dismiss()
        t.reset()
        do { let shown = t.show(reply("Something else"), at: start); #expect(shown != nil) }
    }
}
