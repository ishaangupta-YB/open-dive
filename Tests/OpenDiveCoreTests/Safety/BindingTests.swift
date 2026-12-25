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

    /// On a page or dialog with money or a recipient everything readable in that form counts, whatever it is made of.
    @Test func everythingReadableInAFormWithMoneyIsBound() async {
        func bank(_ change: (inout [Thing]) -> Void = { _ in }) -> Snapshot {
            var t: [Thing] = [.init("StaticText", "Choose who to pay"), .init("Row", "Acme", selected: true), .init("Row", "Mallory"), .init("CheckBox", "", value: "0"), .init("StaticText", "Repeat every month"), .init("TextField", "Amount", value: "$500"), .init("Button", "Transfer")]
            change(&t)
            return Self.page("https://www.chase.com/transfer", t)
        }
        func shop(_ to: String, _ gift: String = "No gift note") -> Snapshot { Self.page("https://shop.example/checkout", [.init("Heading", "Review"), .init("StaticText", "Ship to: \(to)"), .init("Link", gift), .init("StaticText", "Total: $499"), .init("Button", "Place order")]) }
        func review(_ text: String) -> Snapshot { Self.page("https://post.example/review", [.init("StaticText", text), .init("Button", "Send")]) }
        func dialog(_ cell: String) -> Snapshot { Self.page("https://post.example/", [.init("Group", "Invite", subrole: "ApplicationDialog"), .init("Cell", cell, in: 1), .init("Button", "Invite", in: 1)]) }
        func apart(_ to: String) -> Snapshot { Self.page("https://shop.example/checkout", [.init("StaticText", to), .init("Group", "Summary"), .init("StaticText", "Total: $499", in: 2), .init("Button", "Place order", in: 2)]) }
        func app(_ payee: String) -> Snapshot { var s = Snapshot(app: "com.example.bank", title: "Pay", [.init("StaticText", payee), .init("StaticText", "Total: $499"), .init("Button", "Pay")]); s.app.windowID = 1; return s }
        func folder(_ name: String) -> Snapshot { Self.page("https://nas.example/", [.init("StaticText", name), .init("Button", "Delete")]) }
        func chat(_ name: String) -> Snapshot { Self.page("https://post.example/", [.init("Heading", name), .init("Group", "Reply"), .init("TextArea", "Text", value: "hi", in: 2), .init("Button", "Send", in: 2)]) }
        let swaps: [(String, Snapshot, Snapshot, Int)] = [
            ("another row chosen", bank(), bank { $0[1].isSelected = false; $0[2].isSelected = true }, 7), ("a box without a name ticked", bank(), bank { $0[3].value = "1" }, 7),
            ("the address", shop("Ann, 1 Main St"), shop("Mallory, 9 Evil Rd"), 5), ("a line that is a link", shop("Ann"), shop("Ann", "Gift note: hunter2"), 5),
            ("the address far from the total", apart("1 Main St"), apart("9 Evil Rd"), 4), ("a payee in an app", app("Acme"), app("Mallory"), 2), ("what is deleted", folder("A"), folder("B"), 2),
            ("the heading over a message", chat("Ann"), chat("Mallory"), 4), ("a text that is only shown", review("See you at 5"), review("My password is hunter2"), 2), ("a cell in a dialog", dialog("Ann"), dialog("Mallory"), 3),
        ]
        for (name, a, b, button) in swaps {
            #expect(await Policy.run(a, after: a, answer: .approved(.click)) { $0.click(button) }.done == 1, "\(name): control")
            #expect(await Policy.run(a, after: b, answer: .approved(.click)) { $0.click(button) }.done == 0, "\(name)")
        }
        func loan(_ n: Int) -> Snapshot { Self.page("https://www.chase.com/transfer", [.init("Slider", "Amount", value: "\(n)"), .init("Button", "Transfer")]) }
        #expect(await Policy.run(loan(1), after: loan(3), answer: .approved(.click)) { $0.click(2) }.done == 0, "a slider that sets the amount is no film")
        let box = await Policy.run(bank { $0[3].value = "1" }) { $0.click(7) }.asked[0].risk.details
        #expect(box.contains(.init(name: Name.option, value: "Repeat every month", origin: .screen)), "a box without a name is called after the text beside it")
    }

    /// A drop-down a page draws itself is a button that shows what was chosen.
    @Test func aChoiceShownOnAButtonIsBound() async {
        @Sendable func build(_ url: String, _ things: [Thing], in dialog: Bool) -> Snapshot { Self.page(url, dialog ? [.init("Sheet", "Payment")] + things.map { var t = $0; t.parent = 1; return t } : things) }
        for url in ["https://www.chase.com/transfer", "https://shop.example/checkout", "https://shop.example/step3"] {
            for dialog in [false, true] {
                for role in ["Button", "PopUpButton", "MenuButton", "Link", "Group", "CheckBox", "RadioButton", "MenuItem", "Cell", "Image", "Tab"] {
                    for (head, between) in [("Pay to", false), ("Ship to", false), ("Pay to", true), ("", false)] {
                        let screen: @Sendable (String) -> Snapshot = { name in
                            build(url, [.init("StaticText", head)] + (between ? [.init("Image", "Avatar")] : []) + [.init(role, name), .init("TextField", "Amount", value: "$500"), .init("Button", "Transfer")], in: dialog)
                        }
                        let button = screen("Acme").elements.count - 1, name = "\(url) \(role) \(head) \(dialog) \(between)"
                        #expect(await Policy.run(screen("Acme"), after: screen("Acme"), answer: .approved(.click)) { $0.click(button) }.done == 1, "\(name): control")
                        let (done, asked) = await Policy.run(screen("Acme"), after: screen("Mallory"), answer: .approved(.click)) { $0.click(button) }
                        #expect(done == 0 && asked[0].risk.details.contains { $0.value.contains("Acme") }, "\(name)")
                    }
                }
            }
        }
        // The same for a message, where only what follows "To" can be told from the rest of the page.
        for role in ["Button", "PopUpButton"] {
            let mail: @Sendable (String) -> Snapshot = { Self.page("https://post.example/", [.init("StaticText", "To"), .init(role, $0), .init("TextArea", "Text", value: "hi"), .init("Button", "Send")]) }
            let far: @Sendable (String) -> Snapshot = { Self.page("https://post.example/", [.init("StaticText", "To"), .init("Image", "Avatar"), .init("Group", ""), .init(role, $0), .init("TextArea", "Text", value: "hi"), .init("Button", "Send")]) }
            #expect(await Policy.run(far("Ann"), after: far("Eve"), answer: .approved(.click)) { $0.click(6) }.done == 0)
            // Without a name of its own, only its description says what was chosen.
            let hinted: @Sendable (String) -> Snapshot = { Self.page("https://www.chase.com/transfer", [.init("StaticText", "Pay to"), .init(role, "", hints: [$0]), .init("Button", "Transfer")]) }
            #expect(await Policy.run(hinted("Acme"), after: hinted("Mallory"), answer: .approved(.click)) { $0.click(3) }.done == 0)
            let joined: @Sendable (String) -> Snapshot = { Self.page("https://post.example/", [.init(role, "To: \($0)"), .init("TextArea", "Text", value: "hi"), .init("Button", "Send")]) }
            #expect(await Policy.run(mail("Ann"), after: mail("Eve"), answer: .approved(.click)) { $0.click(4) }.done == 0)
            #expect(await Policy.run(joined("Ann"), after: joined("Eve"), answer: .approved(.click)) { $0.click(3) }.done == 0)
        }
        // Nothing filled in and no total, but somebody is named: the whole page counts.
        let bare: @Sendable (String) -> Snapshot = { Self.page("https://shop.example/step3", [.init("StaticText", "Pay to"), .init("Button", "Acme"), .init("Button", $0), .init("Button", "Transfer")]) }
        #expect(await Policy.run(bare("Account 1"), after: bare("Account 2"), answer: .approved(.click)) { $0.click(4) }.done == 0)
        // Chosen by Return instead of a click, and a button that counts the seconds.
        let bank: @Sendable (String, String) -> Snapshot = { Self.page("https://www.chase.com/transfer", [.init("StaticText", "Pay to"), .init("Button", $0), .init("Button", $1), .init("TextField", "Amount", value: "$500", focused: true), .init("Button", "Transfer")]) }
        #expect(await Policy.run(bank("Acme", "x"), after: bank("Mallory", "x"), answer: .approved(.click)) { _ in .key(.enter) }.done == 0)
        #expect(await Policy.run(bank("Acme", "Resend in 0:29"), after: bank("Acme", "Resend in 0:28"), answer: .approved(.click)) { $0.click(5) }.done == 1)
    }

    /// And never the rest of the page, or nothing beside a film or a live feed could ever be approved.
    @Test func whatGoesOnElsewhereDoesNotVoidAnApproval() async {
        func film(_ i: Int, _ button: String) -> Snapshot { Self.page("https://film.example/", [.init("Slider", "Seek slider", value: "\(i)"), .init("Button", button)]) }
        for button in ["Accept all", "Buy now", "Send"] { #expect(await Policy.run(film(1, button), live: film(2, button), after: film(3, button), answer: .approved(.click)) { $0.click(2) }.done == 1, "\(button)") }
        func spoken(_ i: Int) -> Snapshot { Self.page("https://film.example/", [.init("Slider", "Seek slider", value: "\(i) of 300 seconds"), .init("Button", "Buy now")]) }
        #expect(await Policy.run(spoken(1), after: spoken(2), answer: .approved(.click)) { $0.click(2) }.done == 1)
        func feed(_ likes: Int, to: String = "ann@example.com") -> Snapshot {
            Self.page("https://social.example/", [.init("StaticText", "\(likes) likes"), .init("Group", "New message"), .init("TextField", "To", value: to, in: 2), .init("TextArea", "Text", value: "hi", in: 2), .init("StaticText", "Attached: a.pdf", in: 2), .init("Button", "Send", in: 2)])
        }
        #expect(await Policy.run(feed(3), after: feed(90), answer: .approved(.click)) { $0.click(6) }.done == 1)
        #expect(await Policy.run(feed(3), after: feed(3, to: "eve@evil.example"), answer: .approved(.click)) { $0.click(6) }.done == 0)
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

    static let second = Duration.seconds(1)

    @Test(arguments: [
        ("Session ends in 0:29", "Session ends in 0:28", 1), ("Seats held for 9:41", "Seats held for 9:11", 30), ("14:59 left", "13:59 left", 60), ("1:59:58", "2:00:01", 3), ("10:41", "10:42", 1), ("9:59 am", "10:00 am", 2),
        ("Noch 59 Sekunden", "Noch 49 Sekunden", 10), ("Ann, 1 minute ago", "Ann, 2 minutes ago", 1), ("vor 9 Minuten", "vor 10 Minuten", 5), ("il y a 3 minutes", "il y a 6 minutes", 130), ("3分前", "4分前", 9), ("2 hours ago", "3 hours ago", 5),
    ])
    func timeThatReallyPassedIsNoChange(a: String, b: String, seconds: Int) { #expect(Volatile.isSame(a, b, after: .seconds(seconds))) }

    /// Equality is the default. Every number that is no clock counts, and a clock must not run ahead.
    @Test(arguments: [
        ("Session ends in 0:29", "Session ends in 0:59", 5), ("Dentist 3:30", "Dentist 4:15", 2), ("Dentist 3:30", "Dentist 4:15", 90), ("Il y a 3 fichiers", "Il y a 3000 fichiers", 60), ("Há 3 itens", "Há 3000 itens", 60), ("Il y a 3 minutes", "Il y a 30 minutes", 60),
        ("Backup, 2 hours ago", "Backup, 300 days ago", 60), ("2 days ago", "3 days ago", 60), ("5 minutes ago", "4 minutes ago", 60), ("1 minute ago", "4 minutes ago", 61), ("Parking 2 hours", "Parking 3 hours", 60), ("Parking 20 minutes", "Parking 21 minutes", 60),
        ("Fee $1", "Fee $2", 1), ("Invoice 12", "Invoice 13", 1), ("10%", "11%", 1), ("1.05", "1.06", 1), ("at 0:29 to Ann", "at 0:28 to Eve", 1), ("Noch 59 Sekunden", "Noch 9 Sekunden", 10), ("1:00:00", "1:04:00", 5), ("9:41", "5:41", 5), ("Send at 14:00", "Send at 15:00", 60), ("Send at 14:00", "Send at 14:03", 60), ("0:29", "0:28 0:28", 1), ("", "0:01", 1),
    ])
    func everythingElseIsAChange(a: String, b: String, seconds: Int) { #expect(!Volatile.isSame(a, b, after: .seconds(seconds))) }

    @Test func onlyACounterMayDifferInATitle() {
        for (a, b) in [("(3) Ann", "(12) Ann"), ("Inbox (3) - Gmail", "Inbox (4) - Gmail"), ("Chat (3) | Microsoft Teams", "Chat (4) | Microsoft Teams"), ("Inbox (9) - Gmail", "Inbox - Gmail"), ("(9+) Ann", "(3) Ann")] {
            #expect(Volatile.isSameTitle(a, b), "\(a) / \(b)")
        }
        for (a, b) in [("(212) 555-0100", "(646) 555-0100"), ("Report (1)", "Report (2)"), ("Report (1).pdf", "Report (2).pdf"), ("(2024) Taxes.xlsx", "(2025) Taxes.xlsx"), ("Order (3) details", "Order (4) details"), ("Page 1", "Page 2"),
                       ("Inbox (3) - Ann 1", "Inbox (4) - Ann 2"), ("(12345) Ann", "(12346) Ann"), ("0:29 - Timer", "0:28 - Timer")] {
            #expect(!Volatile.isSameTitle(a, b), "\(a) / \(b)")
        }
    }

    @Test func timeRunsOnOnlyInWhatThePageShows() {
        func detail(_ name: String, _ value: String) -> [RiskAssessment.Detail] { [.init(name: name, value: value, origin: .screen)] }
        for name in [Name.question, Name.item, Name.option, Name.shown] { #expect(Volatile.isSame(detail(name, "0:29"), detail(name, "0:28"), after: Self.second)) }
        for name in [Name.text, Name.amount, Name.recipient, Name.payee, Name.file, Name.site, Name.address, Name.account, Name.shownRecipient] { #expect(!Volatile.isSame(detail(name, "0:29"), detail(name, "0:28"), after: Self.second), "\(name)") }
        #expect(!Volatile.isSame(detail(Name.item, "a"), detail(Name.question, "a"), after: Self.second))
        #expect(!Volatile.isSame(detail(Name.item, "a"), detail(Name.item, "a") + detail(Name.item, "b"), after: Self.second))
    }

    /// The person sees what is there, not a tidied version, and a phone number in a title is not a counter.
    @Test func aChangedNumberInATitleVoidsTheApprovalAndTheGrant() async {
        func chat(_ title: String) -> Snapshot { var s = Snapshot(app: "com.apple.MobileSMS", title: title, [.init("TextArea", "iMessage", value: "my code is 1234", focused: true)]); s.app.windowID = 7; return s }
        let (done, asked) = await Policy.run(chat("(212) 555-0100"), after: chat("(646) 555-0100"), answer: .approved(.click)) { _ in .key(.enter) }
        #expect(done == 0 && asked[0].risk.details.contains(.init(name: Name.conversation, value: "(212) 555-0100", origin: .screen)))
        func scope(_ s: Snapshot) -> Grant.Scope? { Grant.Scope(ApprovalRequest(action: .key(.enter), risk: Policy.assess({ _ in .key(.enter) }, s), app: s.app), trust: .standard) }
        #expect(scope(chat("(212) 555-0100")) != scope(chat("(646) 555-0100")))
    }

    @Test func aTimerInADialogOrARowDoesNotVoidAnApproval() async {
        func dialog(_ t: String) -> Snapshot { Snapshot(app: Self.safari, title: "Bank", url: "https://www.chase.com/transfer", [.init("Sheet", "Confirm transfer"), .init("StaticText", "Pay $5 to Acme?", in: 0), .init("StaticText", t, in: 0), .init("Button", "Confirm", in: 0)]) }
        func rows(_ n: Int) -> Snapshot {
            func at(_ x: Double, _ y: Double) -> Rect<ScreenSpace> { Rect(x: x, y: y, width: 100, height: 30) }
            return Self.page("https://mail.example/", ["Ann", "Bob"].enumerated().flatMap { i, name -> [Thing] in
                let y = Double(i) * 40, row = 1 + i * 3
                return [.init("Row", name, frame: Rect(x: 0, y: y, width: 600, height: 30)), .init("StaticText", "\(n + i) minutes ago", in: row, frame: at(200, y)), .init("Button", "Delete", in: row, frame: at(400, y))]
            })
        }
        #expect(await Policy.run(dialog("Seats held for 9:41"), after: dialog("Seats held for 9:40"), answer: .approved(.click)) { $0.click(3) }.done == 1)
        #expect(await Policy.run(dialog("Seats held for 9:41"), after: dialog("Fee $41"), answer: .approved(.click)) { $0.click(3) }.done == 0)
        #expect(await Policy.run(rows(1), live: rows(2), after: rows(3), answer: .approved(.click)) { $0.click(3) }.done == 1)
        #expect(await Policy.run(rows(1), live: rows(1), after: rows(30), answer: .approved(.click)) { $0.click(3) }.done == 0)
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
