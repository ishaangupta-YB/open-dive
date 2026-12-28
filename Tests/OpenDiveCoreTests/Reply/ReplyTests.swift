import Testing
@testable import OpenDiveCore

@Suite struct ReplyTests {
    /// Whatever arrives, and in whatever pieces, what stood there stays as it was.
    @Test func theAnswerOnlyGrows() {
        var r = Reply(), before = ""
        let text = "First,\u{2028}a \"quoted\" word.\r\n\n- one\n  - two\n\n```\n  code\n```"
        for c in text.map(String.init) + [" more"] { r.grow(c); #expect(r.answer.hasPrefix(before)); before = r.answer }
        r.remark("Opening Mail.")
        #expect(r.answer == before && r.remarks == ["Opening Mail."])
        r.add("Then this.")
        #expect(r.answer == before + "\n\nThen this.")
        r.add("Then this.")
        #expect(r.answer == before + "\n\nThen this.", "said twice, shown once")
    }

    @Test func piecesAreCleanedLikeTheWhole() {
        let text = "a\u{202E}b\u{200B}\u{E000}c\u{7}\t\"q\"\r\n  in\u{2029}x👩\u{200D}💻"
        #expect(AnswerText.clean(text) == "abc\t\"q\"\n  in\nx👩\u{200D}💻")
        #expect(text.unicodeScalars.map { AnswerText.clean(String($0)) }.joined() == AnswerText.clean(text))
    }

    /// Twenty steps in quick succession: nobody can read a line that changes faster.
    @Test func aLineStandsLongEnoughToBeRead() {
        let start = ContinuousClock.now
        var p = Pacer(), changes: [Duration] = [], last = ""
        for ms in stride(from: 0, through: 8000, by: 50) {
            let now = start + .milliseconds(ms)
            if ms % 300 == 0, ms < 6000 { p.show("Step \(ms / 300)", at: now) } else { p.advance(at: now) }
            if p.shown != last { changes.append(.milliseconds(ms)); last = p.shown }
        }
        #expect(changes.first == .zero && zip(changes, changes.dropFirst()).allSatisfy { $1 - $0 >= Pacer.least })
        #expect(last == "Step 19", "the last one is not lost")
        p.show("x", at: start + .seconds(9))
        p.show(last, at: start + .seconds(9.1))
        #expect(p.next != nil || p.shown == last)
        p.clear()
        #expect(p.shown.isEmpty && p.next == nil)
    }

    /// A real model ended a task that cannot be done with "I couldn't find a … button", and the bar said "Done" with a tick above it.
    @Test func whatCouldNotBeDoneIsNotCalledDone() {
        for text in ["I couldn't find a \"Send to accounting\" button to press. Safari has three tabs.", "**I could not** log in", "Sorry, I can’t do that.", "Unfortunately, there is no button like that", "I'm sorry, but I was unable to open it", "There's no unread mail."] {
            #expect(AnswerText.beginsWithNo(text), "\(text)")
        }
        for text in ["18% of 249 is 44.82.", "I sent it. I couldn't add the picture.", "No problem, it is saved.", "Note: there is no lamp left, so I ordered two chairs", "", "I can see three tabs", "The page says that I could not know"] {
            #expect(!AnswerText.beginsWithNo(text), "\(text)")
        }
    }
}
