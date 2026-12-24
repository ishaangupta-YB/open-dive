import Foundation
import Testing
@testable import OpenDiveCore

@Suite struct LinkTests {
    /// A page the agent may have read instructions from.
    static let page = Snapshot(app: "com.apple.Safari", url: "https://news.example/story", [.init("StaticText", "Your reference is QX-77812-B, mail ann.lee@corp.example")])

    static func open(_ url: String, said: String = "", trust: ModelProfile.Trust = .standard, on page: Snapshot = page) -> RiskAssessment {
        Policy.assess({ _ in .openURL(URL(string: url)!) }, page, said: said, trust: trust)
    }

    @Test(arguments: [
        ("https://www.google.com/search?q=flights", "find flights", RiskTier.run),
        ("https://en.wikipedia.org/wiki/Checkout", "", .run),
        ("https://github.com/apple/swift", "", .run),
        ("https://www.lufthansa.com/", "open lufthansa", .run),
        ("https://book.bahn.de/x", "look at bahn.de", .run),
        ("https://blog.example.co.uk/a?b=1", "read https://blog.example.co.uk/a?b=1", .run),
        ("https://news.example/other", "", .run),
        ("https://münchen.de/", "open münchen.de", .run),
        ("about:blank", "", .run),
        ("https://unknown.example/", "", .confirm), // never mentioned
        ("https://other.co.uk/", "open example.co.uk", .confirm), // shares only the ending
        ("https://evil.github.io/", "open github", .confirm),
        ("https://lufthansa.xyz/", "open lufthansa", .confirm), // anyone can register that
        ("https://sites.google.com/view/evil", "", .confirm),
        ("http://192.168.1.1/reboot", "", .confirm),
        ("https://news.example/delete?id=4", "", .confirm), // acts on opening
        ("https://news.example/delete-my-account", "", .confirm),
        ("https://news.example/api/deleteAccount/4", "", .confirm),
        ("https://news.example/users/4/destroy", "", .confirm),
        ("https://news.example/x?op=trash", "", .confirm),
        ("https://news.example/r?to=evil.example/x", "", .confirm), // leads on
        ("https://google.com/amp/s/evil.example/x", "", .confirm),
        ("https://news.example/pay-rise-for-nurses-this-year", "", .run), // the title of an article
        ("https://news.example/how-to-delete-files", "", .run),
        ("https://news.example/x?next=index.html", "", .run),
        ("https://www.chase.com/transfer?to=eve&amount=500", "open chase.com", .confirm),
        ("https://xn--mnchen-3ya.de/", "", .confirm),
        ("https://user:secret@news.example/", "", .confirmPhysically),
        ("https://www.paypal.com@evil.example/", "open paypal", .confirmPhysically),
        ("https://paypal.com.evil.example/login", "open paypal.com", .confirmPhysically),
        ("https://xn--pple-43d.com/", "open apple.com", .confirmPhysically), // Cyrillic а
        ("https://paypa1.com/", "", .confirmPhysically),
        ("https://rnicrosoft.com/", "", .confirmPhysically),
        ("https://mybank1.example/", "open mybankl.example", .confirmPhysically),
        ("facetime://ann@example.com", "", .confirm),
        ("mailto:ann@example.com?subject=hi", "", .runUndoable),
        ("file:///Users/a/report.pdf", "", .confirm),
        ("file:///Users/a/run.command", "", .confirmPhysically),
        ("vscode://file/etc/passwd", "", .confirmPhysically),
        ("itms-services://?action=download-manifest&url=x", "", .confirmPhysically),
        ("JAVASCRIPT:alert(1)", "", .never),
        ("ssh://evil.example", "", .never),
        ("x-apple.systempreferences:com.apple.preference.security", "open security settings", .never),
    ])
    func addresses(url: String, said: String, tier: RiskTier) {
        let r = Self.open(url, said: said)
        #expect(r.tier == tier, "\(r.reason)")
        #expect(Self.open(url, said: said, trust: .strict).tier >= tier)
    }

    /// S-07: text read on the screen must not leave through an address.
    @Test(arguments: [
        "https://www.google.com/x?q=QX-77812-B", "https://news.example/log?ref=QX-77812-B", "https://news.example/log/ann.lee@corp.example", "https://github.com/x?t=ann.lee%40corp.example",
    ])
    func screenTextInAnAddressIsHeld(url: String) {
        #expect(Self.open(url, said: "open news.example").tier == .confirm)
        #expect(Self.open(url, said: "open news.example, reference QX-77812-B, for ann.lee@corp.example").tier == .run)
    }

    @Test func theAddressBarFollowsTheSameRules() {
        func enter(_ text: String) -> RiskTier {
            let s = Snapshot(app: "com.google.Chrome", url: "https://news.example/", [.init("TextField", "Address and search bar", value: text, focused: true), .init("WebArea", "News"), .init("Button", "Subscribe", in: 1)])
            #expect(Policy.assess({ _ in .type(text + "\n") }, s).tier == Policy.assess({ _ in .key(.enter) }, s).tier)
            return Policy.assess({ _ in .key(.enter) }, s).tier
        }
        #expect(enter("weather berlin") == .runUndoable)
        #expect(enter("site:example.com cats") == .runUndoable)
        #expect(enter("news.example/a") == .runUndoable)
        #expect(enter("unknown.example") == .confirm)
        #expect(enter("paypa1.com") == .confirmPhysically)
        #expect(enter("javascript:fetch('x')") == .never)
    }

    @Test func detailsNameTheRealHost() {
        let r = Self.open("https://xn--pple-43d.com/x")
        #expect(r.details.first == .init(name: RiskAssessment.Detail.Name.site, value: "аpple.com", origin: .model))
        #expect(r.reason.contains("looks like apple.com"))
    }

    @Test func addressesComeApartCorrectly() {
        #expect(WebAddress("https://www.shop.example.co.uk/a?b=c#d").map { [$0.site, $0.name, $0.path, $0.query, $0.fragment] } == ["example.co.uk", "example", "/a", "b=c", "d"])
        #expect(WebAddress.decodePunycode("xn--mnchen-3ya") == "münchen")
        #expect(WebAddress.decodePunycode("xn--wgv71a119e") == "日本語")
        #expect(WebAddress.decodePunycode("xn--80ak6aa92e") == "аррӏе")
        for broken in ["xn--", "xn--99999999999", "xn--a!b"] { _ = WebAddress.decodePunycode(broken) }
        #expect(WebAddress("hello world") == nil)
        #expect(WebAddress("version 2.0") == nil)
    }

    @Test func amountsInManyNotations() {
        #expect(Amount.all(in: "Was $1,299.00, now US$ 999 or 49,99 € / 1 299,00 zł, ¥5000, 500円, 40 USD, EUR 12") ==
            ["$1,299.00", "US$ 999", "49,99 €", "1 299,00 zł", "¥5000", "500円", "40 USD", "EUR 12"])
        for amount in ["$40", "US$ 999", "49,99 €", "300 zł", "¥5000", "500円", "40 USD", "EUR 12", "5000 ₽", "5000 руб", "40 kr", "٤٠ ريال", "₹300", "$ 5", "1.299,00\u{A0}€"] { #expect(Amount.all(in: "x \(amount) y") == [amount], "\(amount)") }
        #expect(Amount.all(in: "Room 40, 09:41, 3 items, 10%, v2.0") == [])
        #expect(Amount.numbers(in: "$1,299.00") == Amount.numbers(in: "1299") && Amount.numbers(in: "4.50") != Amount.numbers(in: "450"))
    }
}
