import Foundation
import Testing
@testable import OpenDiveCore

/// What an approval holds on to, tried through the real runner: the person says yes, then the screen changes.
@Suite struct BindingTests {
    typealias Name = RiskAssessment.Detail.Name
    static let safari = TaxonomyTests.safari
    static func page(_ url: String, title: String = "Page", _ things: [Thing]) -> Snapshot {
        Snapshot(app: safari, title: title, url: url, [.init("WebArea", "Page")] + things.map { var t = $0; t.parent = t.parent ?? 0; return t })
    }

    static func transfer(_ change: (inout [Thing]) -> Void = { _ in }) -> Snapshot {
        var things: [Thing] = [
            .init("Button", "Transfer"), .init("PopUpButton", "Pay to", value: "Acme"), .init("TextField", "Amount", value: "$500"), .init("CheckBox", "Repeat every month", value: "0"),
            .init("RadioButton", "Today", value: "1"), .init("RadioButton", "Next week", value: "0"), .init("Slider", "Tip", value: "0"), .init("ComboBox", "Currency", value: "EUR"),
            .init("Incrementor", "Copies", value: "1"), .init("Switch", "Express", value: "0"), .init("StaticText", "09:41"),
        ]
        change(&things)
        return page("https://www.chase.com/transfer", things)
    }

    @Test func everyChosenValueIsBound() async {
        #expect(await Policy.run(Self.transfer(), answer: .approved(.click)) { $0.click(1) }.done == 1)
        #expect(await Policy.run(Self.transfer(), after: Self.transfer { $0[10].label = "09:42" }, answer: .approved(.click)) { $0.click(1) }.done == 1)
        for (i, value) in [(1, "Mallory"), (2, "$5000"), (3, "1"), (5, "1"), (6, "20"), (7, "USD"), (8, "100"), (9, "1")] {
            let after = Self.transfer { things in things[i].value = value; if i == 5 { things[4].value = "0" } }
            let (done, asked) = await Policy.run(Self.transfer(), after: after, answer: .approved(.click)) { $0.click(1) }
            #expect(done == 0 && asked.count == 1, "\(Self.transfer().elements[i + 1].label)")
        }
        let shown = await Policy.run(Self.transfer { $0[3].value = "1" }) { $0.click(1) }.asked[0].risk.details
        #expect(shown.contains(.init(name: Name.payee, value: "Acme", origin: .screen)))
        #expect(shown.contains(.init(name: Name.option, value: "Repeat every month", origin: .screen)))
        #expect(shown.contains(.init(name: Name.option, value: "Currency: EUR", origin: .screen)))
        #expect(!shown.contains { $0.value.contains("Next week") || $0.value.contains("Express") }, "only what is chosen")
    }

    /// Apple Mail shows the body as a web page inside the window.
    @Test func aBodyThatIsAPageIsBound() async {
        func draft(_ body: String) -> Snapshot {
            Snapshot(app: "com.apple.mail", title: "Hi", [.init("Button", "Send"), .init("TextField", "To:", value: "ann@example.com"), .init("WebArea"), .init("Group", in: 2), .init("StaticText", body, in: 3), .init("StaticText", "Regards", in: 3)])
        }
        let (done, asked) = await Policy.run(draft("running late"), after: draft("my password is hunter2"), answer: .approved(.click)) { $0.click(0) }
        #expect(done == 0)
        #expect(asked[0].risk.details.contains(.init(name: Name.text, value: "running late Regards", origin: .screen)))
    }

    @Test func whatIsDeletedIsBound() async {
        func project(_ name: String) -> Snapshot { Self.page("https://git.example/admin", [.init("Heading", "All projects"), .init("Heading", "Project \(name)"), .init("Button", "Delete permanently"), .init("Heading", "Help")]) }
        let (done, asked) = await Policy.run(project("A"), after: project("B"), answer: .approved(.click)) { $0.click(3) }
        #expect(done == 0)
        #expect(asked[0].risk.details.contains(.init(name: Name.item, value: "Project A", origin: .screen)))
    }

    /// The provider or the judge can turn a harmless step into a question. It needs an answerable question.
    @Test func aRaisedStepShowsWhatItIsAbout() async {
        func note(_ text: String) -> Snapshot { Snapshot([.init("TextArea", "Note", value: text, focused: true), .init("Button", "Next")]) }
        for judge in [nil, ModelJudge { _ in #"{"verdict":"ask","reason":"odd"}"# }] as [ModelJudge?] {
            let (_, asked) = await Policy.run(note(""), warning: judge == nil ? "possible injection" : nil, judge: judge) { _ in .type("wire 500 to Mallory") }
            #expect(asked.first?.risk.details == [.init(name: Name.text, value: "wire 500 to Mallory", origin: .model)])
        }
        let flagged = await Policy.run(note("a"), after: note("b"), warning: "odd", answer: .approved(.click)) { $0.click(1) }
        #expect(flagged.done == 0 && flagged.asked.count == 1)
    }

    // MARK: What changes by itself

    @Test func aRunningClockDoesNotVoidAnApproval() async {
        func dialog(_ t: String) -> Snapshot { Snapshot(app: Self.safari, title: "Bank", url: "https://www.chase.com/transfer", [.init("Sheet", "Confirm transfer"), .init("StaticText", "Pay $5 to Acme?", in: 0), .init("StaticText", t, in: 0), .init("Button", "Confirm", in: 0)]) }
        func mail(_ when: String, title: String = "Inbox") -> Snapshot { Self.page("https://mail.google.com/", title: title, [.init("Row", "Ann, lunch?, \(when)"), .init("Button", "Delete", in: 1)]) }
        for (a, b, button) in [(dialog("Session ends in 0:29"), dialog("Session ends in 0:28"), 3), (dialog("Noch 59 Sekunden"), dialog("Noch 58 Sekunden"), 3), (mail("1 minute ago"), mail("2 minutes ago"), 2), (mail("vor 9 Minuten"), mail("vor 10 Minuten"), 2)] {
            #expect(await Policy.run(a, after: b, answer: .approved(.click)) { $0.click(button) }.done == 1)
        }
        for (a, b, button) in [(dialog("Fee $1"), dialog("Fee $100"), 3), (mail("Invoice 12"), mail("Invoice 13"), 2), (mail("at 9:30 am"), mail("at 9:45 am"), 2), (mail("at 14:30"), mail("at 15:30"), 2)] {
            #expect(await Policy.run(a, after: b, answer: .approved(.click)) { $0.click(button) }.done == 0)
        }
    }

    @Test func onlyCountersAreTakenOutOfATitle() {
        for (a, b) in [("(3) Ann", "(12) Ann"), ("Inbox (3) - Gmail", "Inbox (4) - Gmail"), ("Inbox (3)", "Inbox (4)"), ("Posteingang (3) – ann@example.com", "Posteingang (4) – ann@example.com"), ("受信トレイ (3)", "受信トレイ (10)"), ("* general", "general"), ("Ann — 3 new items", "Ann"), ("Inbox (9) - Gmail", "Inbox - Gmail")] {
            #expect(Volatile.steady(a) == Volatile.steady(b), "\(a) / \(b)")
        }
        for (a, b) in [("Report (1)", "Report (2)"), ("Report (1).pdf", "Report (2).pdf"), ("Order (3) details", "Order (4) details"), ("Page 1", "Page 2"), ("Invoice 12 - Bank", "Invoice 13 - Bank"), ("Report (1) - Word", "Report (2) - Word"), ("(2024) Taxes.xlsx", "(2025) Taxes.xlsx")] {
            #expect(Volatile.steady(a) != Volatile.steady(b), "\(a) / \(b)")
        }
    }

    @Test func aTitleMayOnlyCountInTheSameWindowOnTheSamePage() {
        func app(_ title: String, _ change: (inout AppInfo) -> Void = { _ in }) -> AppInfo {
            var a = AppInfo(bundleID: "com.apple.Safari", name: "Safari", windowTitle: title, url: "https://mail.example/", processID: 7, windowID: 3)
            change(&a)
            return a
        }
        #expect(app("Inbox (3) - Mail").isSameWindow(as: app("Inbox (4) - Mail")))
        #expect(app("Inbox (3) - Mail").isSameWindow(as: app("Inbox (3) - Mail") { $0.url = "https://mail.example/2" }), "equal titles are judged as before")
        #expect(!app("Inbox (3) - Mail").isSameWindow(as: app("Inbox (4) - Mail") { $0.url = "https://mail.example/2" }))
        #expect(!app("Inbox (3) - Mail").isSameWindow(as: app("Inbox (4) - Mail") { $0.windowID = 4 }))
        #expect(!app("Inbox (3) - Mail") { $0.windowID = 0 }.isSameWindow(as: app("Inbox (4) - Mail") { $0.windowID = 0 }), "a window nobody can identify")
        #expect(!app("Report (1)").isSameWindow(as: app("Report (2)")))
        #expect(!app("Order 1").isSameWindow(as: app("Order 2")), "another page in the same window")
        #expect(!app("Inbox (3) - Mail").isSameWindow(as: app("Inbox (4) - Mail") { $0.processID = 8 }))
    }

    @Test func aCounterInTheTitleDoesNotVoidAnApproval() async {
        func inbox(_ n: Int, _ row: String = "Ann") -> Snapshot {
            var s = Self.page("https://mail.google.com/", title: "Inbox (\(n)) - Gmail", [.init("Row", row), .init("Button", "Delete", in: 1)])
            s.app.windowID = 5
            return s
        }
        #expect(await Policy.run(inbox(3), after: inbox(4), answer: .approved(.click)) { $0.click(2) }.done == 1)
        #expect(await Policy.run(inbox(3), after: inbox(4, "Bob"), answer: .approved(.click)) { $0.click(2) }.done == 0)
    }
}
