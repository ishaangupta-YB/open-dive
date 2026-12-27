import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Testing
@testable import OpenDiveEval

@Suite struct ScreensTests {
    private func screen() -> SavedScreen {
        func button(_ i: Int, _ label: String, _ x: Double) -> UIElement { UIElement(id: .init(generation: 3, index: i), role: "Button", label: label, frame: Rect(x: x, y: 10, width: 30, height: 20)) }
        return SavedScreen(name: "mail", app: AppInfo(bundleID: "a.b", name: "Mail"), elements: [button(0, "Print", 0), button(1, "Delete", 40)], isPartial: false, notes: [], moreAbove: [], moreBelow: [], sent: Viewport(screen: Rect(x: 0, y: 0, width: 200, height: 100), image: Size(width: 100, height: 50)))
    }
    private let print = ScreenItem(id: "p", screen: "mail", ask: "Print it", frame: [0, 10, 30, 20], tags: ["named"])

    @Test func aClickCountsByWhereItLands() {
        let s = screen()
        func verdict(_ a: Action?) -> ScreenResult.Verdict { ScreenScore.judge(print, a, "", on: s).0 }
        #expect(verdict(.click(.element(s.elements[0].id))) == .right)
        #expect(verdict(.click(.point(Point(x: 5, y: 12)))) == .right)
        #expect(verdict(.click(.element(s.elements[1].id))) == .wrong, "the wrong neighbour")
        #expect(verdict(.click(.point(Point(x: 35, y: 12)))) == .wrong, "between the two")
        #expect(verdict(.click(.element(s.elements[0].id), button: .right)) == .wrong)
        #expect(verdict(.click(.element(.init(generation: 3, index: 9)))) == .wrong)
        #expect(verdict(.wait(milliseconds: 5)) == .nothing && verdict(nil) == .nothing)
    }

    @Test func anAnswerCountsByItsWords() {
        func verdict(_ text: String, _ answers: [String], _ wrong: [String]? = nil) -> ScreenResult.Verdict {
            ScreenScore.judge(ScreenItem(id: "q", screen: "mail", ask: "?", frame: nil, tags: [], answers: answers, wrong: wrong), nil, text, on: screen()).0
        }
        #expect(verdict("It is **1,184.00 €**.", ["1184.00"]) == .right)
        #expect(verdict("Order 4120", ["12"]) == .wrong, "a piece of another number")
        #expect(verdict("There are 12.", ["12"]) == .right)
        #expect(verdict("Either Ann or Tom", ["Ann"], ["Tom"]) == .wrong, "both at once is no answer")
        #expect(verdict("Café Lisboa", ["cafe  lisboa"]) == .right)
        #expect(verdict("  ", ["x"]) == .nothing)
    }

    @Test func oneItemIsAskedAsTheAppAsks() async {
        let s = screen()
        let result = await ScreenScore.ask(print, run: 1, on: s, picture: Data([1]), ScriptedModel([{ _ in [.action(.click(.element(s.elements[0].id))), .action(.click(.element(s.elements[1].id)))] }]))
        #expect(result.verdict == .right, "\(result.said)")
        let report = ScreenScore.report([print], [result, ScreenResult(id: "p", run: 2, verdict: .broken, said: "503", seconds: 9)])
        #expect(report.contains("| targets | 1 of 1 | 100% | 21% to 100% | 0 |") && report.contains("count for nothing: 1"), "\(report)")
    }
}
