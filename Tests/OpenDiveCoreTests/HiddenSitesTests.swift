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

    /// The part behind the host is the page's to choose, and must not decide whether the page is hidden.
    @Test(arguments: ["https://bank.example/%zz", "https://bank.example/a b|c", "https://bank.example/[x]?q=[", "https://bank.example/#a#b", "https://bank.example:8443/", "https://bank.example:999999/", "https://me:pw@bank.example/",
                      "https://bank.example./", "https://bank.example?next=/", "blob:https://bank.example/5f1c", "https://BANK.example\\@other.example/"])
    func noAddressSlipsThrough(page: String) { #expect(HiddenSites.contain(page, ["bank.example"])) }

    /// Firefox and Edge name the page inside the address of their reader, encoded.
    @Test func theReaderViewOfAHiddenSiteIsHidden() {
        for page in ["about:reader?url=https%3A%2F%2Fmy.bank.example%2Faccount%3Fa%3Db", "read://https_bank.example/?url=https%3A%2F%2Fbank.example%2F"] { #expect(HiddenSites.contain(page, ["bank.example"]), "\(page)") }
        for page in ["about:reader?url=https%3A%2F%2Fa.example%2F%3Fu%3Dhttps%3A%2F%2Fbank.example", "https://a.example/?u=https%3A%2F%2Fbank.example", "https://a.example/@bank.example", "https://bank.example@a.example/"] { #expect(!HiddenSites.contain(page, ["bank.example"]), "\(page)") }
    }

    /// Most people paste the address of the front page. The login is often on another host of the same site.
    @Test func wwwStandsForTheWholeSite() {
        for page in ["https://bank.example/", "https://login.bank.example/", "https://www.bank.example/"] { #expect(HiddenSites.contain(page, ["www.bank.example"]), "\(page)") }
        #expect(!HiddenSites.contain("https://other.com/", ["www.com"]) && HiddenSites.contain("https://www.com/", ["www.com"]))
    }

    @Test func otherAlphabetsAreOneNameHoweverTheyAreWritten() {
        let sites = Set(["MÜNCHEN.example", "bücher.example"].compactMap(HiddenSites.host))
        for page in ["https://xn--mnchen-3ya.example/", "https://münchen.example/", "https://XN--BCHER-KVA.example/x", "https://bu\u{308}cher.example/"] { #expect(HiddenSites.contain(page, sites), "\(page)") }
    }
}
