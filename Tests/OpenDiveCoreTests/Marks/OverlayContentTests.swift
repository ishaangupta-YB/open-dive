import OpenDiveTestKit
import Testing
@testable import OpenDiveCore

@Suite struct OverlayContentTests {
    static func state(_ phase: SessionState.Phase) -> SessionState {
        var s = SessionState()
        s.phase = phase
        s.reply = Reply(answer: "Hello")
        s.color = .red
        s.cursor = .init(at: Point(x: 1, y: 2), gesture: .press, step: 3)
        s.marks = [Mark(id: 1, shape: .badge, text: "1 : 0")]
        return s
    }

    @Test func aWorkingSessionShowsEverything() {
        let c = OverlayContent(Self.state(.working))
        #expect(c.marks.count == 1 && c.reply == nil && c.cursor?.step == 3 && !c.isWaiting)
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
        #expect(OverlayContent(done).marks.count == 1)
        #expect(OverlayContent(SessionState()).isEmpty)
    }
}
