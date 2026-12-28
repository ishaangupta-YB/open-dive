import Foundation
import OpenDiveCore
import OpenDiveTestKit
import Testing
@testable import OpenDiveModels

@Suite struct GuideTests {
    @Test func guidesAreShortAndGiveNoOrders() {
        for (id, text) in AppGuides.all {
            #expect(text.count < 460 && text.hasSuffix("."), "\(id) \(text.count)")
            #expect(!text.lowercased().contains("password") && ScreenText.clean(text, limit: 1_000) == text, "\(id)")
        }
        #expect(AppGuides.text(for: "com.example.unknown") == nil)
        #expect(Set(AppGuides.tried.keys).isSubset(of: AppGuides.all.keys))
    }

    /// Once for each app, before its first screen, and nothing at all when nobody passes them.
    @Test func eachAppIsExplainedOnce() async {
        for isOn in [true, false] {
            let desk = FakeDesktop(items: [.init("Button", "One"), .init("Button", "Two")])
            let click: ScriptedModel.Turn = { h in [ModelEvent.action(Action.click(h.find("One")))] }
            let open: ScriptedModel.Turn = { _ in [ModelEvent.action(Action.openApp("Mail"))] }
            let look: ScriptedModel.Turn = { _ in [ModelEvent.look] }
            let end: ScriptedModel.Turn = { _ in [ModelEvent.finished(summary: "")] }
            let model = ScriptedModel([click, open, look, end])
            @Sendable func about(_ id: String) -> String? { "about " + id }
            let yes = FakeApprover(answer: { _ in .approved(.click) })
            let runner = TaskRunner(driver: desk, model: model, policy: StandardPolicy(ownBundleID: "dev.own"), approver: yes, guide: isOn ? about : nil)
            _ = await runner.run("x")
            var notes: [String] = []
            for case .note(let words) in await runner.transcript where words.hasPrefix("about ") { notes.append(words) }
            #expect(notes.count == Set(notes).count && (notes.isEmpty == !isOn), "\(notes)")
        }
    }
}
