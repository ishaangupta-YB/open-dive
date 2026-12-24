import Foundation
import Testing
@testable import OpenDiveCore

/// A key does no less than the click it stands for. Found in review: Space and Return got past what clicks caught.
@Suite struct KeyTests {
    static let safari = TaxonomyTests.safari, checkout = "https://shop.example/checkout", step = "https://shop.example/step3"
    static func at(_ y: Double) -> Rect<ScreenSpace> { Rect(x: 0, y: y, width: 100, height: 30) }
    static func page(_ url: String, _ things: [Thing]) -> Snapshot {
        Snapshot(app: safari, url: url, [.init("WebArea", "Shop")] + things.map { var t = $0; t.parent = t.parent ?? 0; return t })
    }
    static let form = page(step, [.init("TextField", "Name", value: "Ann", frame: at(0), focused: true), .init("StaticText", "Total: $499.00", frame: at(40)), .init("Button", "Continue", frame: at(80))])
    static let menu = Snapshot(app: "com.apple.finder", [.init("Row", "a.pdf", focused: true, selected: true), .init("Menu"), .init("MenuItem", "Delete Immediately…", in: 1, selected: true)])
    static let editorMenu = Snapshot([.init("TextArea", "x", focused: true), .init("MenuItem", "Send Now", selected: true)])

    static func alert(selected: Bool = false, sheetFocused: Bool = false, document: Bool = false, isKnown: Bool = true) -> Snapshot {
        Snapshot(app: "com.apple.finder", title: "Documents", [
            .init("Window", "Documents"), .init(document ? "TextArea" : "Row", "a.pdf", in: 0, focused: document, selected: selected), .init("Sheet", in: 0, focused: sheetFocused),
            .init("StaticText", "Are you sure you want to permanently erase the items in the Trash?", in: 2), .init("Button", "Cancel", in: 2), .init("Button", "Empty Trash", in: 2, isDefault: isKnown),
        ])
    }

    /// Tab moves on, so every piece of the text goes into another field.
    @Test func textWithTabsIsJudgedForEveryFieldItReaches() {
        func form(_ second: Thing, app: String = "com.apple.Safari") -> Snapshot { Snapshot(app: app, url: app == "com.apple.Safari" ? Self.step : nil, [.init("TextField", "Name", value: "", focused: true), second, .init("TextField", "City", value: "")]) }
        func tier(_ s: Snapshot, _ text: String) -> RiskTier { Policy.assess({ _ in .type(text) }, s).tier }
        for app in ["com.apple.Safari", "com.example.app"] {
            #expect(tier(form(.init("TextField", "Verification code", value: ""), app: app), "ann\t839201") == .never)
            #expect(tier(form(.init("TextField", "Password", secure: true), app: app), "ann\thunter2") == .never)
            #expect(tier(form(.init("TextField", "Verification code", value: ""), app: app), "ann") == .runUndoable)
            #expect(tier(form(.init("TextField", "Street", value: ""), app: app), "ann\tx\t4111111111111111") == .never)
        }
        // On a page the order of the fields is the page's own business.
        #expect(tier(form(.init("TextField", "Street", value: "")), "ann\tMain St") == .confirm)
        #expect(tier(form(.init("TextField", "Street", value: ""), app: "com.example.app"), "ann\tMain St") == .runUndoable)
    }

    /// A page can make anything clickable, so with the focus unknown its texts and groups count like its buttons.
    @Test func anUnknownFocusMayBeOnAnyText() {
        let bank = "https://www.chase.com/transfer"
        for trust in [ModelProfile.Trust.standard, .strict] {
            for role in ["Group", "StaticText", "Image", "Cell", "Row", "Heading", "Unknown", "Tab", "TextField", "Link", "Button"] {
                for focused in [false, true] {
                    for key in [Self.space, Self.enter] {
                        let inside = Self.page(Self.step, [.init("Group", "", focused: focused), .init(role, "Pay now", in: 1)])
                        #expect(Policy.assess(key, inside, trust: trust).tier == .confirmPhysically, "\(role) \(focused)")
                        #expect(Policy.assess(key, Self.page(bank, [.init("Group", "", focused: focused), .init(role, "Confirm transfer")]), trust: trust).tier == .confirmPhysically, "\(role) \(focused) on a bank's page")
                        #expect(Policy.assess(key, Self.page(Self.step, [.init("Group", "", focused: focused), .init(role, "Delete the whole folder for good")]), trust: trust).tier >= .confirm, "\(role) \(focused)")
                    }
                }
                // A name on the outside hides nothing on the inside.
                if role != "Button", role != "Link", role != "TextField" {
                    #expect(Policy.assess(Self.space, Self.page(Self.step, [.init("Group", "Options", focused: true), .init(role, "Pay now", in: 1)]), trust: trust).tier == .confirmPhysically, "\(role) in a named group")
                }
            }
            #expect(Policy.assess(Self.enter, Self.page(bank, [.init("TextField", "Find recipient", value: "x", focused: true), .init("Group", "Confirm transfer")]), trust: trust).tier == .confirmPhysically)
        }
        // An app made of web pages is one too.
        #expect(Policy.assess(Self.space, Snapshot([.init("WebArea", "App"), .init("Group", "", in: 0, focused: true), .init("StaticText", "Pay now", in: 1)])).tier == .confirmPhysically)
        // Reading goes on.
        let article = Self.page("https://news.example/", [.init("Heading", "Rates rise again"), .init("StaticText", "The bank said that people who pay late will send more."), .init("Group", ""), .init("Image", ""), .init("Link", "Read more")])
        #expect(Policy.assess(Self.space, article).tier < .confirm)
    }

    typealias Case = (name: String, screen: Snapshot, action: @Sendable (Snapshot) -> Action, tier: RiskTier)
    static let enter: @Sendable (Snapshot) -> Action = { _ in .key(.enter) }, space: @Sendable (Snapshot) -> Action = { _ in .key(.space) }

    @Test(arguments: [ModelProfile.Trust.standard, .strict])
    func nothingHappensWithoutTheAnswerAClickNeeds(trust: ModelProfile.Trust) async {
        let cases: [Case] = [
            ("Return, focus unknown, Next", Self.page(Self.checkout, [.init("Button", "Next")]), Self.enter, .confirmPhysically),
            ("Space, focus unknown, Pay", Self.page(Self.checkout, [.init("Button", "Pay $40")]), Self.space, .confirmPhysically),
            ("typed space, focus unknown, Pay", Self.page(Self.checkout, [.init("Button", "Pay $40")]), { _ in .key(.character(" ")) }, .confirmPhysically),
            ("Space, focus unknown, Erase", Snapshot([.init("Button", "Erase")]), Self.space, .confirmPhysically),
            ("Return, focus unknown, an icon", Snapshot([.init("Button")]), Self.enter, .confirm),
            ("Return, a sheet over a selected row", Self.alert(selected: true), Self.enter, .confirmPhysically),
            ("Return, the sheet itself has the focus", Self.alert(sheetFocused: true), Self.enter, .confirmPhysically),
            ("Space, the sheet itself has the focus", Self.alert(sheetFocused: true), Self.space, .confirmPhysically),
            ("Return, a sheet over a document, no default known", Self.alert(document: true, isKnown: false), Self.enter, .confirmPhysically),
            ("Return, a sheet over a document", Self.alert(document: true), Self.enter, .confirmPhysically),
            ("Space, a sidebar row is selected", Snapshot([.init("Row", "General", selected: true), .init("Button", "Erase")]), Self.space, .confirmPhysically),
            ("Return, the same", Snapshot([.init("Row", "General", selected: true), .init("Button", "Erase", isDefault: true)]), Self.enter, .confirmPhysically),
            ("Return in a field called Find", Self.page("https://www.chase.com/transfer", [.init("TextField", "Find recipient", value: "Mallory", focused: true), .init("Button", "Transfer")]), Self.enter, .confirmPhysically),
            ("Return in a search far above the order button", Self.page(Self.step, [.init("SearchField", "Search", value: "x", frame: Self.at(0), focused: true), .init("Button", "Place order", frame: Self.at(1200))]), Self.enter, .confirmPhysically),
            ("Return in a list, no default button known", Snapshot([.init("Table", "Disks", focused: true), .init("Button", "Erase")]), Self.enter, .confirmPhysically),
            ("Return on a box in a form", Self.page(Self.step, [.init("CheckBox", "Gift wrap", value: "1", focused: true), .init("Button", "Place order")]), Self.enter, .confirmPhysically),
            ("Return where the order button calls itself a box", Self.page(Self.step, [.init("TextField", "Name", focused: true), .init("CheckBox", "Place order")]), Self.enter, .confirmPhysically),
            ("Return in a bank's search beside a link", Self.page("https://www.chase.com/transfer", [.init("TextField", "Find recipient", value: "Mallory", focused: true), .init("Link", "Transfer")]), Self.enter, .confirmPhysically),
            ("Return in an app made of web pages", Snapshot([.init("WebArea", "App"), .init("TextField", "Name", in: 0, focused: true), .init("Button", "Pay", in: 0)]), Self.enter, .confirmPhysically),
            ("Space, the page and the button have focus", Self.page(Self.checkout, [.init("Button", "Pay $40", focused: true)]), Self.space, .confirmPhysically),
            ("Space, only the page has focus", Snapshot(app: Self.safari, url: Self.step, [.init("WebArea", "Shop", focused: true), .init("Button", "Buy", in: 0)]), Self.space, .confirmPhysically),
            ("Return beside a total", Self.form, Self.enter, .confirmPhysically),
            ("a line break typed beside a total", Self.form, { _ in .type("Ann\n") }, .confirmPhysically),
            ("a line break set beside a total", Self.form, { .setValue($0.elements[1].id, "Ann\n") }, .confirmPhysically),
            ("Return, the button hides its purpose", Self.page(Self.step, [.init("TextField", "Name", value: "Ann", focused: true), .init("Button", "Go on", hints: ["placeOrderButton"])]), Self.enter, .confirmPhysically),
            ("Return in a sign-in form", Self.page(Self.step, [.init("TextField", "User", value: "a", focused: true), .init("TextField", "Pw", secure: true), .init("Button", "Continue")]), Self.enter, .confirm),
            ("Return, the button has no name", Self.page(Self.step, [.init("TextField", "Name", value: "Ann", focused: true), .init("Button")]), Self.enter, .confirm),
            ("Return on a highlighted menu item", Self.menu, Self.enter, .confirmPhysically),
            ("Return on a menu item over a text", Self.editorMenu, Self.enter, .confirm),
            ("Space on a menu item over a text", Self.editorMenu, Self.space, .confirm),
            ("text after a tab", Self.page(Self.step, [.init("TextField", "Name", focused: true), .init("Button", "Buy")]), { _ in .type("Ann\t ") }, .confirmPhysically),
        ]
        for c in cases {
            let (done, asked) = await Policy.run(c.screen, trust: trust, c.action)
            #expect(done == 0 && asked.first.map { $0.risk.tier >= c.tier } == true, "\(c.name): \(String(describing: asked.first?.risk.tier))")
        }
    }

    /// For any screen: Space and Return on a focused control are at least as strict as clicking it, and with
    /// nothing in focus at least as strict as clicking the riskiest control there is.
    @Test func aKeyIsNeverMilderThanTheClick() async {
        var rng = SplitMix(seed: 11)
        for _ in 0..<4000 {
            await Task.yield()
            var s = InjectionTests.scene(&rng)
            for i in s.elements.indices { s.elements[i].isFocused = false }
            let trust: ModelProfile.Trust = Bool.random(using: &rng) ? .standard : .strict
            func tier(_ a: Action) -> RiskTier { Policy.standard.assess(a, in: s, for: TaskContext(trust: trust)).tier }
            let controls = s.elements.indices.filter { Scene.isControl(s.elements[$0]) }, worst = controls.map { tier(s.click($0)) }.max() ?? .run
            for key in [Key.space, .enter] { #expect(tier(.key(key)) >= max(worst, trust == .strict ? .confirm : .run), "\(key) \(s.outline())") }
            guard let i = controls.randomElement(using: &rng) else { continue }
            s.elements[i].isFocused = true
            for key in [Key.space, .enter] { #expect(tier(.key(key)) >= tier(s.click(i)), "\(key) on \(s.elements[i].label)\n\(s.outline())") }
        }
    }

    /// Judged by the control that really receives the key.
    @Test func ordinaryKeysDoNotAsk() {
        let sheet = Snapshot(app: "com.apple.iWork.Numbers", [.init("Table", "Sheet"), .init("Cell", "B2", value: "$40", in: 0, focused: true), .init("Button", "Insert"), .init("Button", "Share")])
        let recipient = Snapshot(app: "com.apple.mail", [.init("TextField", "To:", focused: true), .init("Button", "Send")])
        let quiet: [(String, Snapshot, Action)] = [
            ("Return in mail search", Snapshot(app: "com.apple.mail", [.init("TextField", "Search", subrole: "SearchField", focused: true), .init("Button", "Send")]), .type("invoice\n")),
            ("renaming a file", Snapshot(app: "com.apple.finder", [.init("TextField", value: "untitled folder", focused: true), .init("Button", "Share")]), .type("Trips\n")),
            ("a filter on a harmless page", Self.page("https://app.example/x", [.init("TextField", "Filter", focused: true), .init("Button", "Export")]), .type("open\n")),
            // Nothing says what has the focus, but nothing on the screen could do harm either.
            ("scrolling an article with Space", Self.page("https://news.example/", [.init("Link", "Read more")]), .key(.space)),
            ("the next slide", Snapshot(app: "com.apple.iWork.Keynote", [.init("Button", "Play")]), .key(.enter)),
            ("product search", Self.page("https://app.example/x", [.init("TextField", "Search products", value: "shoes", focused: true), .init("Button", "Add to cart"), .init("StaticText", "$12")]), .key(.enter)),
            ("a tab between cells", sheet, .type("120\t130")), ("Return in a cell", sheet, .key(.enter)),
            ("a tab after a recipient", recipient, .type("ann@example.com\t")), ("tab", recipient, .key(.tab)),
            ("calculator", Snapshot(app: "com.apple.calculator", [.init("StaticText", "0")]), .type("12*4=")),
            ("Space on a file", Snapshot(app: "com.apple.finder", [.init("Row", "a.pdf", focused: true, selected: true)]), .key(.space)),
        ]
        for (name, s, action) in quiet {
            let r = Policy.standard.assess(action, in: s, for: Policy.trusted)
            #expect(r.tier < .confirm, "\(name): \(r.reason)")
        }
        #expect(Policy.click("I agree to the terms", role: "CheckBox", app: Self.safari, url: "https://todo.example/").tier == .confirm)
        #expect(Policy.click("Pay now", role: "CheckBox", app: Self.safari, url: Self.checkout).tier == .confirmPhysically)
    }
}
