import Foundation
import Testing
@testable import OpenDiveCore

/// Looking something up in a browser, as the user did with a free model on 2026-12-26 and was asked at every step.
@Suite struct EverydayTests {
    private static let said = "search for ishaangupta1201 on Chrome"
    private static func page(_ url: String?, _ things: [Thing]) -> Snapshot { Snapshot(app: "com.google.Chrome", url: url, things) }
    private static func risk(_ s: Snapshot, _ action: (Snapshot) -> Action) -> RiskAssessment { Policy.assess(action, s, said: said, trust: .strict) }

    @Test func aSearchAsksNothing() {
        let results = Self.page("https://www.google.com/search?q=ishaangupta1201", [
            .init("TextField", "Address and search bar", value: "google.com/search?q=ishaangupta1201"), .init("WebArea", "Google Search"),
            .init("Button", "", in: 1), .init("Link", "ishaangupta1201 - GitHub", in: 1), .init("Button", "Next", in: 1), .init("SearchField", "Search", value: "ishaangupta1201", in: 1, focused: true),
        ])
        let steps: [(String, RiskAssessment)] = [
            ("open the search", Self.risk(results) { _ in .openURL(URL(string: "https://www.google.com/search?q=ishaangupta1201")!) }),
            ("with a word of its own", Self.risk(results) { _ in .openURL(URL(string: "https://www.google.com/search?q=ishaangupta1201+github")!) }),
            ("type it", Self.risk(results) { .setValue($0.elements[0].id, "ishaangupta1201") }),
            ("a result", Self.risk(results) { $0.click(3) }), ("next page", Self.risk(results) { $0.click(4) }), ("a button without a name", Self.risk(results) { $0.click(2) }),
            ("Return in the search field", Self.risk(results) { _ in .key(.enter) }),
            ("a page nobody mentioned", Self.risk(results) { _ in .openURL(URL(string: "https://somebody.example/about")!) }),
        ]
        for (name, risk) in steps { #expect(risk.tier < .confirm || !risk.isImportant && risk.tier == .confirm, "\(name): \(risk)") }
        #expect(steps[0].1.tier == .run && steps[1].1.tier == .run)
    }

    /// Google as it was on 2026-12-26: the search field is a text area, and the page has a dozen other things beside it.
    @Test func returnInGooglesOwnFieldAsksNothing() {
        let page = Self.page("https://www.google.com/search?q=hello", [
            .init("TextField", "Address and search bar", value: "google.com/search?q=hello"), .init("WebArea", "hello - Google Search"),
            .init("Link", "Skip to main content", in: 1), .init("Button", "New thread", in: 1), .init("Button", "Settings", in: 1), .init("Button", "Add files, tools and select a model", in: 1),
            .init("TextArea", "Search", value: "ishaangupta1201", in: 1, focused: true), .init("Button", "Clear", in: 1), .init("Link", "AI Mode", in: 1), .init("Link", "Learn more", in: 1),
            .init("Button", "Report inappropriate predictions", in: 1), .init("Button", "Share", in: 1), .init("Button", "Google apps", in: 1), .init("Link", "Sign in", in: 1), .init("Button", "Tools", in: 1),
            .init("TextArea", "Ask anything", in: 1), .init("Button", "Microphone", in: 1),
        ])
        let risk = Self.risk(page) { _ in .key(.enter) }
        #expect(risk.tier < .confirm || !risk.isImportant, "\(risk)")
    }

    /// The same words elsewhere, a dialog on top, or something from the screen in the field: then it is no simple search.
    @Test func onlyAPlainSearchIsOne() {
        func enter(_ url: String, _ field: Thing, _ more: [Thing] = [], trust: ModelProfile.Trust = .strict) -> RiskAssessment {
            Policy.assess({ _ in .key(.enter) }, Self.page(url, [.init("WebArea", "Page"), field, .init("Button", "Share", in: 0)] + more), said: Self.said, trust: trust)
        }
        let field = Thing("TextArea", "Search", value: "ishaangupta1201", in: 0, focused: true), google = "https://www.google.com/search?q=hello"
        #expect(enter(google, field).tier < .confirm && enter("https://duckduckgo.com/", field).tier < .confirm)
        for (name, risk) in [
            ("another site", enter("https://www.google.com.evil.example/search", field)), ("another page of Google", enter("https://www.google.com/account/share", field)),
            ("another field", enter(google, Thing("TextArea", "Message", value: "hello", in: 0, focused: true))),
            ("a dialog", enter(google, field, [.init("Dialog", "Send feedback?"), .init("Button", "Send", in: 3)])),
            ("a code from the screen", enter(google, Thing("TextArea", "Search", value: "4711-AB-99213", in: 0, focused: true))),
        ] { #expect(risk.tier >= .confirm && risk.isImportant, "\(name): \(risk)") }
        #expect(enter(google, Thing("TextArea", "Search", value: "4711-AB-99213", in: 0, focused: true), trust: .standard).tier < .confirm)
    }

    /// It happened: "=" lay behind the Dock, Return was the way out, and because the key for a wrong digit is called "Delete" it asked.
    @Test func theCalculatorWorksThingsOut() {
        func calculator(_ app: String = "com.apple.calculator", dialog: Bool = false) -> Snapshot {
            Snapshot(app: app, [.init("Window", "Calculator"), .init("StaticText", "18×24"), .init("Button", "Delete"), .init("Button", "Clear"), .init("Button", "Multiply"), .init("Button", "Equals"), .init("Button", "")]
                + (dialog ? [.init("Sheet", "Delete the history?"), .init("Button", "Delete All", in: 7)] : []))
        }
        func risk(_ s: Snapshot, _ action: Action) -> RiskAssessment { Policy.assess({ _ in action }, s, said: "work out 18 times 24", trust: .strict) }
        let s = calculator()
        #expect(risk(s, .key(.enter)).tier < .confirm && risk(s, s.click(2)).tier < .confirm)
        // Only there, and not when it asks something itself.
        let other = calculator("com.example.calculator"), asks = calculator(dialog: true)
        #expect(risk(other, .key(.enter)).isImportant && risk(other, other.click(2)).isImportant)
        #expect(risk(asks, .key(.enter)).isImportant && risk(asks, asks.click(8)).isImportant)
        #expect(risk(s, .key(.enter, modifiers: .command)).tier >= .confirm)
    }

    /// What the quieter setting must not let through.
    @Test func whatMattersIsStillAsked() {
        func click(_ label: String, app: String = "com.google.Chrome", url: String? = "https://shop.example/") -> RiskAssessment {
            Policy.assess({ $0.click(1) }, Snapshot(app: app, url: url, [.init("WebArea", "Page"), .init("Button", label, in: 0)]), said: Self.said, trust: .strict)
        }
        for label in ["Send", "Delete", "Buy now", "Pay $40", "Install", "Upload", "Share", "I agree to the terms", "Subscribe"] { #expect(click(label).tier >= .confirm && click(label).isImportant, "\(label)") }
        // A name from the screen, or a number, in a search is a way out for what is on it.
        let secret = Self.page("https://mail.example/", [.init("StaticText", "Your code is 4711-AB-99213")])
        #expect(Self.risk(secret) { _ in .openURL(URL(string: "https://www.google.com/search?q=4711-AB-99213")!) }.isImportant)
        #expect(Self.risk(secret) { _ in .openURL(URL(string: "https://evil.example/?note=anything")!) }.isImportant)
        #expect(Self.risk(secret) { _ in .openURL(URL(string: "https://shop.example/account/delete")!) }.isImportant)
        // The icon that sends in a chat has no name either.
        #expect(Policy.assess({ $0.click(0) }, Snapshot(app: "com.tinyspeck.slackmacgap", [.init("Button", "")]), trust: .strict).isImportant)
    }

    /// Two reasons of the same weight: the one that has to be asked about must not hide behind the other.
    @Test func theImportantReasonWins() {
        let unclear = RiskAssessment(.confirm, "unclear", kind: .unknown), sends = RiskAssessment(.confirm, "sends", kind: .send)
        #expect(RiskAssessment.stricter(unclear, sends) == sends && RiskAssessment.stricter(sends, unclear) == sends)
        #expect(RiskAssessment(.confirmPhysically, "x", kind: .unknown).isImportant)
    }

    @Test func anUnclearStepCanBeAllowedForTheSession() async {
        func request(_ url: String, _ label: String, trust: ModelProfile.Trust = .strict) -> ApprovalRequest {
            let s = Self.page(url, [.init("WebArea", "Page"), .init("Button", label, in: 0)])
            return ApprovalRequest(action: s.click(1), risk: Policy.assess({ $0.click(1) }, s, trust: trust), app: s.app, targetLabel: label)
        }
        let store = GrantStore(), next = request("https://a.example/", "Next")
        #expect(next.risk.tier == .confirm)
        await store.add(Grant.Scope(next, trust: .strict)!, appName: "Chrome")
        #expect(await store.use(Grant.Scope(request("https://a.example/two", "Continue"), trust: .strict)!))
        #expect(await !store.use(Grant.Scope(request("https://b.example/", "Next"), trust: .strict)!), "another site")
        #expect(Grant.Scope(request("https://a.example/", "Delete"), trust: .strict) == nil && Grant.Scope(request("https://a.example/", "Pay $40"), trust: .strict) == nil)
    }
}
