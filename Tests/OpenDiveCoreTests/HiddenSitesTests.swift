import OpenDiveCore
import Testing

@Suite struct HiddenSitesTests {
    @Test(arguments: [("https://www.bank.example/x", "www.bank.example"), ("Bank.example", "bank.example"), ("*.bank.example", "bank.example"), (" bank.example. ", "bank.example"), ("münchen.de", "xn--mnchen-3ya.de")])
    func whatAPersonTypesBecomesAHost(typed: String, host: String) { #expect(HiddenSites.host(typed) == host) }

    @Test func subdomainsAndWrappedAddressesCount() {
        let sites: Set = ["bank.example"]
        for page in ["https://bank.example/", "http://my.bank.example/a?b", "view-source:https://bank.example", "HTTPS://BANK.EXAMPLE"] { #expect(HiddenSites.contain(page, sites), "\(page)") }
        for page in ["https://notbank.example/", "https://bank.example.org/", "https://a.example/?u=bank.example", "about:blank", ""] { #expect(!HiddenSites.contain(page, sites), "\(page)") }
    }
}
