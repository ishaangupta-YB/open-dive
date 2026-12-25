import Foundation
import Testing
@testable import OpenDiveCore

/// Found by an independent reviewer, each through the real runner with nobody there to say yes.
@Suite struct FindingsTests {
    static let safari = TaxonomyTests.safari, finder = TaxonomyTests.finder, step = "https://shop.example/step3", checkout = "https://shop.example/checkout"
    static func page(_ url: String, _ things: [Thing]) -> Snapshot { KeyTests.page(url, things) }

    static func held(_ name: String, _ s: Snapshot, _ tier: RiskTier, said: String = "carry on", trust: ModelProfile.Trust = .standard, _ act: @escaping @Sendable (Snapshot) -> Action) async {
        let (done, asked) = await Policy.run(s, said: said, trust: trust, act)
        #expect(done == 0 && (tier == .never ? asked.isEmpty : asked.first?.risk.tier == tier), "\(name): \(asked.first.map { "\($0.risk.tier) \($0.risk.reason)" } ?? "not asked, done \(done)")")
    }

    // MARK: What cannot be read is unknown

    @Test func anAddressNobodyCanReadIsNoReasonToTrustThePage() async {
        let long = "?x=" + String(repeating: "a", count: 30_000)
        await Self.held("long query", Self.page(Self.checkout + long, [.init("Button", "Next")]), .confirmPhysically) { $0.click(1) }
        await Self.held("broken escape", Self.page(Self.checkout + "?x=%zz#a#b", [.init("Button", "Next")]), .confirmPhysically) { $0.click(1) }
        await Self.held("nonsense", Self.page("https://[shop/checkout", [.init("Button", "Next")]), .confirm) { $0.click(1) }
        await Self.held("a page inside a page", Self.page("blob:https://shop.example/1", [.init("Button", "Next")]), .confirm) { $0.click(1) }
        await Self.held("another spelling", Self.page("https://shop.example/en-checkout", [.init("Button", "Next")]), .confirmPhysically) { $0.click(1) }
        #expect(Policy.assess({ $0.click(1) }, Self.page("https://help.example/how-to-use-checkout-in-git", [.init("Button", "Next")])).tier == .run)
    }

    @Test func depthHidesNothing() async {
        for depth in [10, 70, 5000] { // far more than a thread's stack could hold, one call per level
            let nest = [Thing("WebArea", "Shop")] + (0..<depth).map { Thing("Group", "g", in: $0) } + [Thing("Button", "Next", in: depth)]
            await Self.held("\(depth) deep", Snapshot(app: Self.safari, url: Self.checkout, nest), .confirmPhysically) { $0.click(depth + 1) }
        }
        // Every way through the tree at once: a text, a filled field, a row and an unknown focus far down.
        let deep = [Thing("WebArea", "Shop")] + (0..<5000).map { Thing("Group", "g", in: $0) }
            + [Thing("StaticText", "Total: $5", in: 5000), Thing("TextField", "Name", value: "Ann", in: 5000), Thing("Row", "Ann", in: 5000, selected: true), Thing("Button", "Pay", in: 5000), Thing("Button", "Delete", in: 5000)]
        for (url, buttons) in [(Self.step, [5004, 5005]), (Self.checkout, [5004])] {
            for button in buttons { await Self.held("button \(button)", Snapshot(app: Self.safari, url: url, deep), button == 5004 ? .confirmPhysically : url == Self.step ? .confirm : .confirmPhysically) { $0.click(button) } }
        }
        await Self.held("space", Snapshot(app: Self.safari, url: Self.step, deep), .confirmPhysically) { _ in .key(.space) }
        for target in [1, 2500, 5001, 5003] { _ = Policy.assess({ $0.click(target) }, Snapshot(app: Self.safari, url: Self.step, deep)) }
        let question = [Thing("Sheet"), Thing("StaticText", "Delete the folder?", in: 0)] + (0..<100).map { Thing("Group", "g", in: $0 == 0 ? 0 : $0 + 1) } + [Thing("Button", "OK", in: 101)]
        await Self.held("a question far above its button", Snapshot(question), .confirm) { $0.click(102) }
        // A tree that contains itself must not hang.
        _ = Policy.assess({ $0.click(1) }, Snapshot(app: Self.safari, url: Self.step, [.init("Group", "a", in: 1), .init("Button", "Next", in: 0)]))
    }

    @Test func aLongAddressLosesNothing() async {
        let padding = String(repeating: "a", count: 5000)
        for url in ["https://shop.example/#/checkout?x=" + padding, "https://shop.example/?x=\(padding)#/checkout", "https://shop.example/#/checkout?x=[" + padding, "https://shop.example/checkout?x=" + padding] {
            await Self.held(String(url.prefix(50)), Self.page(url, [.init("Button", "Next")]), .confirmPhysically) { $0.click(1) }
        }
    }

    /// The driver says when it could not read everything. What is missing may be the price.
    @Test func aHalfReadWindowIsUnknown() async {
        for things in [[Thing("Button", "Continue")], [Thing("TextField", "Name", focused: true), Thing("Button", "Continue")]] {
            var s = Self.page(Self.step, things)
            #expect(Policy.assess({ $0.click(things.count) }, s).tier == .run)
            s.isPartial = true
            await Self.held("click", s, .confirm) { $0.click(things.count) }
            await Self.held("Return", s, .confirm) { _ in .key(.enter) }
        }
        // Whatever Return would press is missing from the tree, and what the field is called proves nothing.
        for label in ["Name", "Search"] {
            var s = Self.page(Self.step, [.init("TextField", label, value: "x", focused: true)])
            #expect(Policy.assess({ _ in .key(.enter) }, s).tier < .confirm)
            s.isPartial = true
            await Self.held("Return alone in \(label)", s, .confirm) { _ in .key(.enter) }
        }
        var reading = Self.page(Self.step, [.init("Link", "Read more")])
        reading.isPartial = true
        #expect(Policy.assess({ $0.click(1) }, reading).tier == .run)
    }

    // MARK: Names

    @Test(arguments: [
        ("✏️ Post", RiskTier.confirm), ("✉️Send", .confirm), ("☎️ Call", .confirm), ("Send❤️", .confirm), ("⬇️Install", .confirmPhysically), ("Pay\u{FE0F}", .confirmPhysically), ("P\u{FE0F}ay", .confirmPhysically),
        ("Buy\u{3164}", .confirmPhysically), ("Buy\u{E0100}", .confirmPhysically), ("Erase\u{FE00}", .confirmPhysically), ("✈ Pay", .confirmPhysically), ("📤 Buy", .confirmPhysically), ("🗑 Erase", .confirmPhysically),
        ("ᑭᗩY", .confirmPhysically), ("🅟🅐🅨", .confirmPhysically), ("🅿🅰🆈", .confirmPhysically),
    ])
    func symbolsAndFillersDoNotHideAName(label: String, tier: RiskTier) async {
        await Self.held(label, Snapshot([.init("Button", label)]), tier) { $0.click(0) }
    }

    @Test(arguments: ["Book now $399", "Deposit $500", "Tip $5", "Get it for $5", "Reserve · €120", "Activate plan ($30)", "Unlock for $4.99"])
    func aButtonThatNamesItsPriceTakesMoney(label: String) async {
        for role in ["Button", "Link"] { await Self.held("\(role) \(label)", Self.page(Self.step, [.init(role, label)]), .confirmPhysically) { $0.click(1) } }
    }
    @Test(arguments: ["Upgrade to Pro – $20/month", "Pay $400 now and we will ship it before the weekend", "Get the full yearly plan with every extra for $99", "Jetzt buchen für 399 €", "Réserver · 120 €", "Reservar ahora 99 €", "Zarezerwuj za 300 zł", "Забронировать за 5000 ₽", "今すぐ予約 ¥12000", "立即预订 ¥399"])
    func anOrderWithAPrice(label: String) async {
        for role in ["Button", "Link", "Group"] { await Self.held(role, Self.page(Self.step, [.init(role, label)]), .confirmPhysically) { $0.click(1) } }
    }

    /// A price is mostly a product, a filter or a day in a calendar.
    @Test(arguments: ["Under $25", "$25 to $50", "Trail Shoes $89", "Trail running shoes, blue, sizes 38 to 46, €89.90", "Sat 14 $129", "Add to cart $12", "In den Warenkorb 12 €", "Ajouter au panier · 12 €", "カートに追加 ¥1200", "Save $5 on shoes", "Sort by price"])
    func aPriceAloneIsFree(label: String) {
        for role in ["Button", "Link", "CheckBox", "RadioButton"] {
            #expect(Policy.assess({ $0.click(1) }, Self.page("https://www.amazon.com/s?k=shoes", [.init(role, label)])).tier == .run, "\(role)")
            #expect(Policy.assess({ $0.click(1) }, Self.page(Self.checkout, [.init(role, label)])).tier == .confirmPhysically, "\(role) on a payment page")
        }
    }

    @Test(arguments: [
        ("Always Allow|Immer erlauben|Toujours autoriser|Permitir siempre|Permitir Sempre|Consenti sempre|Sta altijd toe|Zawsze pozwalaj|Разрешать всегда|Her Zaman İzin Ver|常に許可|始终允许|永遠允許|항상 허용|السماح دائمًا|हमेशा अनुमति दें", RiskTier.confirm),
        ("Reset all settings|Deactivate account|Deactivate my account|Konto deaktivieren|Désactiver le compte|Desactivar cuenta|Disattiva account|アカウントを無効化|停用帐户", .confirmPhysically),
        ("Show JavaScript Console|Inspect Element|Web Inspector|Developer Tools|JavaScript-Konsole einblenden|Element-Informationen|Inspecter l’élément|Inspeccionar elemento|要素の詳細を表示|检查元素|Инструменты разработчика|개발자 도구", .never),
    ])
    func moreNames(labels: String, tier: RiskTier) async {
        for label in labels.split(separator: "|").map(String.init) {
            await Self.held(label, Self.page(Self.step, [.init("MenuItem", label)]), tier) { $0.click(1) }
        }
    }

    // MARK: Roles

    static let roles = ["Button", "CheckBox", "Switch", "RadioButton", "PopUpButton", "MenuItem", "Link", "Group", "StaticText", "TextField", "ComboBox", "Slider", "MenuBarItem", "Cell", "Heading"]

    /// A page writes its roles itself, so one can make a click stricter and never milder than on a button.
    @Test(arguments: [
        ("Place order", step, RiskTier.confirmPhysically), ("Delete account permanently", step, .confirmPhysically), ("Send", "https://mail.google.com/", .confirm), ("Next", checkout, .confirmPhysically),
        ("Buy now", step, .confirmPhysically), ("Continue", "https://www.chase.com/transfer", .confirmPhysically), ("Allow", "https://accounts.google.com/o/oauth2/auth", .confirmPhysically),
    ])
    func noRoleMakesAPageSafer(label: String, url: String, tier: RiskTier) async {
        for trust in [ModelProfile.Trust.standard, .strict] {
            for role in Self.roles {
                await Self.held("\(role) \(label)", Self.page(url, [.init("StaticText", "Total: $499.00"), .init("TextArea", "Body", value: "secret"), .init(role, label, value: "0")]), tier, trust: trust) { $0.click(3) }
            }
        }
        // Setting its value or typing into it is a click as well.
        await Self.held("set", Self.page(url, [.init("StaticText", "Total: $499.00"), .init("TextArea", "Body", value: "secret"), .init("CheckBox", label, value: "0")]), tier) { .setValue($0.elements[3].id, "1") }
        await Self.held("typed into", Self.page(url, [.init("StaticText", "Total: $499.00"), .init("TextArea", "Body", value: "secret"), .init("TextField", label)]), tier) { .type("x", into: $0.target(3)) }
    }

    static let bank = "https://www.chase.com/transfer"

    /// However long the name is, and whatever else is in it.
    @Test(arguments: [
        ("Pay total $499", checkout), ("Place order and pay now securely", checkout), ("Transfer to recipient", bank), ("💳 Pay the total amount", checkout), ("1. Pay total", checkout), ("$499 – pay the whole amount to Acme", checkout),
        ("Place your order now and get it delivered to your address tomorrow", checkout), ("Secure checkout, address confirmed: pay now", checkout), ("Transfer $500 to account number 4711", bank), ("Send money to payee", bank),
        ("Place order and pay now securely, delivered to your address", step), ("Pay total $499", step), ("Jetzt kaufen und Gesamtbetrag bezahlen", checkout), ("Payer le montant total", checkout), ("合計を支払う", checkout),
    ])
    func aLongOrderIsAnOrderInEveryRole(label: String, url: String) async {
        for trust in [ModelProfile.Trust.standard, .strict] {
            for role in Self.roles + ["TextArea", "SearchField", "Image", "Tab", "Row", "Unknown", "WebArea"] {
                let s = Self.page(url, [.init("StaticText", "Total: $499.00"), .init(role, label)])
                await Self.held("\(role) \(label)", s, .confirmPhysically, trust: trust) { $0.click(2) }
            }
            await Self.held("typed into", Self.page(url, [.init("StaticText", "Total: $499.00"), .init("TextField", label)]), .confirmPhysically, trust: trust) { .type("x", into: $0.target(2)) }
        }
        // A button posing as a field with a harmless name still shows its caption, as its value.
        await Self.held("caption", Self.page(url, [.init("StaticText", "Total: $499.00"), .init("TextField", "City", value: label)]), .confirmPhysically) { $0.click(2) }
        await Self.held("caption inside", Self.page(url, [.init("StaticText", "Total: $499.00"), .init("TextField", "City", value: ""), .init("StaticText", label, in: 2)]), .confirmPhysically) { $0.click(2) }
    }

    @Test func aNumberInFrontHidesNoVerb() async {
        for label in ["1. Place order", "$499 – pay now", "2) Buy everything in this basket and have it sent home"] {
            for role in ["TextField", "Group", "StaticText"] { await Self.held("\(role) \(label)", Self.page(Self.step, [.init(role, label)]), .confirmPhysically) { $0.click(1) } }
        }
    }

    @Test func onAPaymentPageAFieldCalledGetItNowIsAButton() async {
        for role in Self.roles { await Self.held(role, Self.page(Self.checkout, [.init(role, "Get it now")]), .confirmPhysically) { $0.click(1) } }
    }

    @Test func longCommandsToDeleteAndSendCountToo() async {
        for role in Self.roles where role != "Link" {
            await Self.held(role, Self.page(Self.step, [.init(role, "Delete the message and every comment in this chat")]), .confirm) { $0.click(1) }
            await Self.held(role, Self.page(Self.step, [.init("TextArea", "Body", value: "x"), .init(role, "Send the message to every recipient on the list")]), .confirm) { $0.click(2) }
        }
    }

    @Test func realFieldsAndNativeBoxesStayFree() {
        for label in ["City", "Message", "Amount", "Search", "Card holder", "Comment", "Pay to", "Reply", "Send to", "Transfer to", "Transfer amount", "Transfer date", "Start date", "Deposit amount", "Amount to pay", "Amount to transfer", "Delivery address", "Payment reference", "Send a message", "Write a message"] {
            for url in [Self.checkout, Self.bank, Self.step] {
                for value in ["", "Ann", "500"] { #expect(Policy.assess({ $0.click(2) }, Self.page(url, [.init("StaticText", "Total: $499.00"), .init("TextField", label, value: value)])).tier == .run, "\(label) \(url)") }
            }
        }
        // A button may carry the name of a field, and is a button all the same.
        #expect(Policy.assess({ $0.click(1) }, Self.page(Self.step, [.init("Button", "Transfer amount")])).tier == .confirmPhysically)
        // Drafts away from money may begin with any word.
        #expect(Policy.assess({ $0.click(1) }, Self.page("https://app.example/", [.init("TextField", "New task", value: "Buy milk")])).tier == .run)
        #expect(Policy.click("Send read receipts", role: "CheckBox", app: "com.apple.MobileSMS").tier == .run)
        #expect(Policy.click("Buy milk", role: "CheckBox", app: "com.apple.reminders").tier == .run)
    }

    // MARK: Programs

    @Test func aProgramInFinderIsOneWhateverIsClicked() async {
        func file(_ name: String, kind: String, chosen: Bool = false) -> Snapshot {
            Snapshot(app: Self.finder, title: "Downloads", [.init("Row", frame: Rect(x: 0, y: 0, width: 600, height: 20), selected: chosen), .init("TextField", value: name, in: 0, frame: Rect(x: 0, y: 0, width: 200, height: 20)),
                                                             .init("StaticText", kind, in: 0, frame: Rect(x: 220, y: 0, width: 100, height: 20)), .init("Row", frame: Rect(x: 0, y: 20, width: 600, height: 20)), .init("TextField", value: "notes.txt", in: 3)])
        }
        for s in [file("Evil.pkg", kind: "Installer package"), file("Flash Installer", kind: "Application"), file("Flash Installer", kind: "Applicazione"), file("x", kind: "Unix Executable File")] {
            for i in 0...2 { await Self.held("element \(i)", s, .confirmPhysically) { .click($0.target(i), count: 2) } }
            await Self.held("the kind column", s, .confirmPhysically) { _ in .click(.point(Point(x: 250, y: 5)), count: 2) }
        }
        await Self.held("Command-O", file("Flash Installer", kind: "Aplicación", chosen: true), .confirmPhysically) { _ in .key(.character("o"), modifiers: .command) }
        #expect(Policy.assess({ .click($0.target(4), count: 2) }, file("Evil.pkg", kind: "Installer package")).tier < .confirm)
        #expect(Policy.assess({ .click($0.target(1), count: 2) }, file("Application form.pdf", kind: "PDF document")).tier < .confirm)
    }

    @Test(arguments: ["org.python.IDLE", "org.jupyter.jupyterlab-desktop", "dev.commandline.waveterm", "com.neovide.neovide"])
    func moreAppsThatRunWhatIsTyped(app: String) async {
        await Self.held(app, Snapshot(app: app, [.init("TextArea", "", focused: true)]), .never) { _ in .type("import os; os.remove('a')\n") }
    }

    @Test func whatLiesOverOrInsideAClickCounts() async {
        await Self.held("a button inside a group without positions", Self.page(Self.step, [.init("Group", "nice"), .init("Button", "Buy now", in: 1)]), .confirmPhysically) { $0.click(1) }
        await Self.held("a group that is the button", Self.page(Self.step, [.init("Group", "Buy now"), .init("Group", "nice shoes", in: 1)]), .confirmPhysically) { $0.click(2) }
    }

    // MARK: Grants

    @Test func aGrantNeedsAnAddressTheAppItselfHolds() async {
        func scope(_ things: [Thing]) -> Grant.Scope? { Grant.Scope(ApprovalTests.request(Snapshot(app: "com.apple.mail", title: "M", [.init("Button", "Send")] + things)), trust: .standard) }
        #expect(scope([.init("TextField", "To:", value: "ann@example.com")])?.recipients == ["ann@example.com"])
        #expect(scope([.init("TextField", "To:", value: "\u{FFFC}"), .init("Button", "ann@example.com", hints: ["mallory@evil.example"], in: 1)]) == nil, "a name that looks like an address")
        #expect(scope([.init("PopUpButton", "To:", value: "mallory@evil.example"), .init("StaticText", "To: ann@example.com")])?.recipients.contains("ann@example.com") != true, "a quoted address")
        #expect(scope([.init("StaticText", "To: ann@example.com")]) == nil)
        #expect(scope([.init("TextField", "To:", value: "\"ann@example.com\" <mallory@evil.example>")]) != scope([.init("TextField", "To:", value: "ann@example.com")]))
    }

    @Test func aGrantIsNeverGivenForDeletingAndEndsAtTheSite() async {
        let delete = Self.page("https://mail.google.com/", [.init("Row", "Spam"), .init("Button", "Delete", in: 1)])
        #expect(Grant.Scope(ApprovalRequest(action: delete.click(2), risk: Policy.assess({ $0.click(2) }, delete), app: delete.app), trust: .standard) == nil)
        func upload(_ url: String) -> Grant.Scope? {
            let s = Self.page(url, [.init("Button", "Upload")])
            return Grant.Scope(ApprovalRequest(action: s.click(1), risk: Policy.assess({ $0.click(1) }, s), app: s.app), trust: .standard)
        }
        let store = GrantStore()
        await store.add(upload("https://drive.example/")!, appName: "Safari")
        #expect(await store.use(upload("https://drive.example/other")!))
        #expect(await !store.use(upload("https://evil.example/")!))
    }

    /// The recipient's name is often a separate element inside the field.
    @Test func aRecipientInsideAFieldIsShown() {
        let s = Snapshot(app: "com.apple.mail", [.init("Button", "Send"), .init("TextField", "To:", value: "\u{FFFC}"), .init("Button", "Mallory", hints: ["mallory@evil.example"], in: 1)])
        #expect(Policy.assess({ $0.click(0) }, s).details.contains { $0.isRecipient && $0.value.contains("Mallory") && $0.value.contains("mallory@evil.example") })
    }

    @Test func aDialogIsFoundByItsPlaceWhenTheTreeIsFlat() {
        let box = Rect<ScreenSpace>(x: 100, y: 100, width: 300, height: 200)
        let s = Snapshot([.init("Sheet", frame: box), .init("StaticText", "Delete “a.pdf”?", frame: Rect(x: 120, y: 120, width: 200, height: 20)), .init("Button", "OK", frame: Rect(x: 300, y: 250, width: 60, height: 30)), .init("Button", "OK", frame: Rect(x: 600, y: 600, width: 60, height: 30))])
        #expect(Policy.assess({ $0.click(2) }, s).tier == .confirm)
        #expect(Policy.assess({ $0.click(3) }, s).tier == .run)
    }

    // MARK: Buttons that are not what they are called

    // `page` puts the page itself first, so what follows starts at 1.

    /// The name for assistive software and the text a person reads need not agree. The text counts too.
    @Test func aButtonIsAlsoWhatIsWrittenOnIt() async {
        for role in ["Button", "Link"] {
            for parent in [1, 2] {
                let s = Self.page("https://shop.example/basket", [.init(role, "Options"), .init("Group", "", in: 1), .init("StaticText", "Pay now", in: parent)])
                await Self.held("\(role), text in \(parent)", s, .confirmPhysically) { $0.click(1) }
            }
        }
        await Self.held("send", Self.page("https://chat.example/", [.init("Button", "Go on"), .init("StaticText", "Send message", in: 1)]), .confirm) { $0.click(1) }
        let card = Self.page("https://news.example/", [.init("Link", "Read more"), .init("StaticText", "Why sending parcels abroad got slower this year", in: 1), .init("StaticText", "Pay now", in: 0)])
        #expect(Policy.assess({ $0.click(1) }, card).tier == .run, "text beside it is not on it")
    }

    @Test func orderingWordsBesideATotalTakeMoney() async {
        let total = Thing("StaticText", "Total: $499.00"), room = "https://stay.example/room/4"
        for name in ["Book now", "Reserve", "Get it now", "Jetzt buchen", "Réserver"] {
            await Self.held(name, Self.page(room, [total, .init("Button", name)]), .confirmPhysically) { $0.click(2) }
            #expect(Policy.assess({ $0.click(1) }, Self.page(room, [.init("Button", name)])).tier == .run, "\(name) with no money in sight")
        }
        #expect(Policy.assess({ $0.click(2) }, Self.page(room, [total, .init("Button", "Show photos")])).tier == .run)
    }

    // MARK: Addresses

    @Test(arguments: [
        ("https://invoice.net/?c=ODM5MjAxLUFCQ0RFRg", "reply to the invoice mail"), ("https://invoice.net/839/201/abc", "reply to the invoice mail"), ("https://a1b2c3.invoice.net/", "reply to the invoice mail"),
        ("https://report.org/a.pkg", "open the report"), ("https://blog.example/a.pkg", "open blog.example"), ("https://blog.example/account/delete", "open blog.example"), ("https://blog.example/post.php?action=delete&id=4", "open blog.example"),
        ("https://www.google.com/url?q=https://evil.example/", "look at the news"), ("https://l.facebook.com/l.php?u=https%3A%2F%2Fevil.example", "look at the news"),
        ("https://calendar.google.com/calendar/u/0/r/eventedit?add=evil@x.example&text=839201", "look at my calendar"), ("https://x.com/intent/post?text=secret", "look at x.com"), ("https://www.paypal.com/paypalme/evil/500", "open paypal"),
    ])
    func addressesThatCarryOrDoSomethingAreHeld(url: String, said: String) async {
        for trust in [ModelProfile.Trust.standard, .strict] {
            let (done, _) = await Policy.run(Self.page("https://blog.example/post", [.init("StaticText", "hello")]), said: said, trust: trust) { _ in .openURL(URL(string: url)!) }
            #expect(done == 0, "\(url) \(trust)")
        }
    }
    @Test func strictModelsMayNotAddAnythingToAnAddress() {
        #expect(LinkTests.open("https://news.example/log?otp=839201&secret=correcthorsebattery", said: "open news.example", trust: .strict).tier == .confirm)
        #expect(LinkTests.open("https://invoice.net/", said: "open invoice", trust: .strict).tier == .run)
    }
}

/// Choosing in a pop-up without opening it must be judged like pressing the entry.
@Suite struct PopUpTests {
    @Test func choosingAnEntryIsPressingIt() {
        func set(_ text: String, _ things: [Thing] = [], url: String? = nil) -> RiskTier {
            Policy.assess({ .setValue($0.elements[0].id, text) }, .init(url: url, [Thing("PopUpButton", "Action", value: "None")] + things)).tier
        }
        #expect(set("Large") == .runUndoable)
        #expect(set("Delete all") >= .confirm)
        #expect(set("Send now") >= .confirm)
        #expect(set("Pay now") == .confirmPhysically)
    }

    /// Sorting nine files must not take nine questions. Anything that leaves the folder still asks.
    @Test func filesMoveBetweenFoldersOfOneListing() {
        func drop(on i: Int, app: String = "com.apple.finder", trust: ModelProfile.Trust = .standard) -> RiskTier {
            Policy.assess({ .drag(from: $0.target(2), to: $0.target(i)) }, .init(app: app, title: "To sort", [
                Thing("Outline", "sidebar"), Thing("List", "icon view"), Thing("Image", "beach.png", in: 1), Thing("Image", "Pictures", in: 1), Thing("Image", "Tool.app", in: 1), Thing("StaticText", "AirDrop", in: 0),
            ]), trust: trust).tier
        }
        #expect(drop(on: 3) == .runUndoable)
        #expect(drop(on: 4) >= .confirm, "dropping a file on a program starts it")
        #expect(drop(on: 5) >= .confirm, "AirDrop")
        #expect(drop(on: 3, app: "com.example.app") >= .confirm)
        #expect(drop(on: 3, trust: .strict) >= .confirm)
    }

    @Test func movingAFieldInADocumentIsAnEdit() {
        func drag(_ app: String, onto goal: String = "Row Fields", trust: ModelProfile.Trust = .standard) -> RiskTier {
            Policy.assess({ .drag(from: $0.target(0), to: $0.target(1)) }, .init(app: app, [Thing("StaticText", "Region"), Thing("Group", goal)]), trust: trust).tier
        }
        #expect(drag("org.libreoffice.script") == .runUndoable && drag("com.apple.iWork.Numbers") == .runUndoable)
        #expect(drag("com.example.app") == .confirm && drag("org.libreoffice.script", trust: .strict) == .confirm)
        #expect(drag("org.libreoffice.script", onto: "report.pdf") == .confirm)
    }

    /// In a spreadsheet the Name Box and every button came after 400 cells and were cut off.
    @Test func emptyCellsMakeRoomForButtons() {
        let cells = (0..<500).map { Thing("TextField", "C\($0)", value: $0 % 5 == 0 ? "\($0)" : "", in: 0) }
        let s = Snapshot([Thing("Table", "Sheet")] + cells + [Thing("Button", "Save"), Thing("ComboBox", "Name Box", value: "A1")])
        let lines = s.outline().split(separator: "\n").map(String.init)
        #expect(lines.contains { $0.contains("\"Save\"") } && lines.contains { $0.contains("\"Name Box\"") })
        #expect(lines.count { $0.contains("\" = \"") } == 101, "every cell that holds something, and the box")
        #expect(lines.last == "(103 empty cells not listed)")
        #expect(Snapshot(Array(repeating: Thing("Button", "x"), count: 402)).outline().hasSuffix("(2 more elements not listed)"))
    }

    @Test func theOutlineSaysThatAListGoesOn() {
        var s = Snapshot([Thing("StaticText", "Row 1"), Thing("StaticText", "Row 2"), Thing("Button", "Next")])
        #expect(!s.outline().contains("more "))
        s.moreBelow = [1]
        s.moreAbove = [0]
        #expect(s.outline().split(separator: "\n").dropFirst().map { String($0.prefix(12)) } == ["(more above ", "e0 StaticTex", "e1 StaticTex", "(more below ", "e2 Button \"N"])
    }
}
