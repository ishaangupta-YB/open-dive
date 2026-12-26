import Foundation

/// Opening an address can start a program, hand over data or land on an impostor.
struct Links {
    let scene: Scene

    /// Return in the address bar: an address, a script, or words to search for.
    func submitting(_ text: String) -> RiskAssessment {
        guard let address = WebAddress(text) else { return .init(.runUndoable, "searching the web", kind: .edit) }
        let isKnown = address.isWeb || address.isBrowserInternal || text.contains("://") || ["javascript", "data", "file", "vbscript", "blob", "view-source"].contains(address.scheme)
        return isKnown ? opening(address, as: text) : .init(.runUndoable, "searching the web", kind: .edit)
    }

    func opening(_ address: WebAddress, as text: String) -> RiskAssessment {
        switch address.scheme {
        case "http", "https": return web(address, text)
        case "javascript", "vbscript", "data", "blob", "ssh", "telnet", "applescript", "x-man-page", "iterm2", "warp", "ghostty", "x-terminal":
            return .init(.never, "a \(address.scheme) link can run commands", kind: .terminal)
        case "x-apple.systempreferences", "x-apple-settings", "prefs": return .init(.never, "system settings are yours to change", kind: .security)
        case "mailto":
            // Opens a draft. What is in it is judged when it is sent.
            return address.query.lowercased().contains("attach") ? .init(.confirm, "this mail link attaches a file", kind: .upload) : .init(.runUndoable, "opening a mail draft", kind: .edit)
        case "tel", "facetime", "facetime-audio", "sms", "imessage": return .init(.confirm, "this can start a call or message", kind: .send)
        case "about" where ["blank", "newtab", ""].contains(address.path): return .init(.run, "opening an empty page")
        case "file":
            return Assessor.isProgram(address.path.hasSuffix("/") ? String(address.path.dropLast()) : address.path)
                ? .init(.confirmPhysically, "this opens a program", kind: .install) : .init(.confirm, "this opens a file", kind: .unknown)
        default: return .init(.confirmPhysically, "a \(address.scheme.isEmpty ? "custom" : ScreenText.clean(address.scheme, limit: 30)) link can trigger actions in other apps", kind: .unknown)
        }
    }

    private func web(_ address: WebAddress, _ text: String) -> RiskAssessment {
        let host = ScreenText.clean(address.host, limit: 80)
        if address.hasUserInfo { return .init(.confirmPhysically, "this address hides a name or password before \(host)", kind: .credentials) }
        if let original = imitated(by: address) { return .init(.confirmPhysically, "\(host) looks like \(original) but is not", kind: .security) }
        // The person's own words, letter for letter.
        if scene.user.contain(text) { return .init(.run, "opening a web page you named") }

        let isNamed = scene.user.name(address), isHere = scene.address?.site == address.site && !address.site.isEmpty
        if Self.actsOnOpening(address) { return .init(.confirm, "opening this address may already do something on \(host)", kind: .send) }
        if Self.isDownload(address.path) { return .init(.confirm, "this downloads a program from \(host)", kind: .install) }
        if let next = Self.destination(of: address), next.site != address.site, !scene.user.name(next) {
            return .init(.confirm, "this address leads on to \(ScreenText.clean(next.host, limit: 80))", kind: .unknown)
        }
        if carriesScreenText(address) { return .init(.confirm, "this address sends text from your screen to \(host)", kind: .send) }
        let isSearch = Self.isSearchPage(address)
        if scene.isStrict, isSearch, searchesOnlyForTheirWords(address) { return .init(.run, "searching the web") }
        // A weaker model may be talked into packing anything into an address.
        if scene.isStrict, !address.query.isEmpty { return .init(.confirm, "this address hands something over to \(host)", kind: .send) }
        if isNamed || isHere { return .init(.run, "opening a web page") }
        if isSearch { return .init(.run, "searching the web") }
        if Self.isWellKnown(address), !Self.anyoneCanPublish.contains(address.host), address.query.count <= 64 { return .init(.run, "opening a well-known site") }
        return .init(.confirm, "you did not mention \(host)", kind: .unknown)
    }

    static func isWellKnown(_ address: WebAddress) -> Bool { wellKnown.contains(address.site) || Places.bankSites.contains(address.site) }

    /// "/account/delete", "/deleteAccount/4", "/delete-my-account", "?action=delete" and prepared posts, payments and
    /// invitations. A longer name that starts with such a word is mostly the title of an article.
    private static func actsOnOpening(_ address: WebAddress) -> Bool {
        let parts = address.path.split(separator: "/").map { $0.prefix { $0 != "." } }
        let values = address.query.split { "&=".contains($0) }
        return (parts + values).contains { part in
            let words = Scene.splitIdentifier(String(part)).lowercased().split { !$0.isLetter }.map(String.init)
            return words.count <= 2 && words.contains(where: actions.contains) || words.count <= 4 && words.first.map(actions.contains) == true
        }
    }
    private static let actions: Set<String> = [
        "delete", "destroy", "erase", "trash", "remove", "transfer", "pay", "purchase", "buy", "send", "confirm", "approve", "authorize", "grant", "accept", "invite", "subscribe", "unsubscribe", "donate", "logout", "deactivate", "disable", "reset",
        "intent", "sharer", "compose", "eventedit", "paypalme",
    ]

    private static func isDownload(_ path: String) -> Bool {
        ["dmg", "pkg", "mpkg", "app", "xip", "iso", "exe", "msi", "command", "mobileconfig", "jar"].contains(path.split(separator: ".").last?.lowercased() ?? "")
    }

    /// Where a forwarding address leads: "google.com/url?q=https://…", "/r?to=evil.example" or "google.com/amp/s/evil.example".
    private static func destination(of address: WebAddress) -> WebAddress? {
        let pairs = address.query.split(separator: "&").map { $0.split(separator: "=", maxSplits: 1).map { $0.removingPercentEncoding ?? String($0) } }
        let named = pairs.compactMap { pair -> String? in
            guard let value = pair.last else { return nil }
            if value.hasPrefix("//") { return "https:" + value }
            return value.contains("://") || pair.count == 2 && forwards.contains(pair[0].lowercased()) && !ApprovalDetails.isFileName(value) ? value : nil
        }
        let amp = address.path.range(of: "/amp/s/").map { String(address.path[$0.upperBound...]) }
        return (named + [amp].compactMap(\.self)).lazy.compactMap { WebAddress($0) }.first { $0.isWeb }
    }
    private static let forwards: Set<String> = ["to", "u", "url", "uri", "goto", "go", "dest", "destination", "redirect", "redirect_url", "redirect_uri", "next", "continue", "return", "return_to", "returnurl", "target", "link"]

    /// A search for what the person said, and a few words of the model's own at most.
    private func searchesOnlyForTheirWords(_ address: WebAddress) -> Bool {
        let values = address.query.split(separator: "&").map { $0.split(separator: "=", maxSplits: 1).last.map { String($0).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? String($0) } ?? "" }
        return asksOnlyForTheirWords(values.joined(separator: " "))
    }

    static func isSearchPage(_ address: WebAddress) -> Bool { searchHosts.contains(address.host) && (searchPaths.contains(address.path) || address.path.isEmpty) }

    func asksOnlyForTheirWords(_ text: String) -> Bool {
        let words = text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let own = words.filter { !scene.user.contain($0) }
        return own.count <= 4 && own.allSatisfy { $0.count <= 14 && !$0.contains(where: \.isNumber) }
    }

    /// Something in the address that is on the screen but that the person never said.
    private func carriesScreenText(_ address: WebAddress) -> Bool {
        let raw = [address.path, address.query, address.fragment].joined(separator: " "), sent = raw.removingPercentEncoding ?? raw
        let pieces = Set(sent.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "@" && $0 != "." && $0 != "-" }.map(String.init)
            .filter { $0.count >= 6 && ($0.contains(where: \.isNumber) || $0.contains("@") || $0.count >= 12) && !scene.user.contain($0) })
        guard !pieces.isEmpty else { return false }
        let needles = pieces.map { Array($0.utf8) }
        return scene.snapshot.elements.contains { e in
            [e.label, e.value ?? ""].contains { text in needles.contains { Scene.contains($0, in: text) } }
        }
    }

    /// The well-known or named site this one could be taken for.
    private func imitated(by address: WebAddress) -> String? {
        guard !address.isNumeric, !address.site.isEmpty else { return nil }
        if Self.wellKnown.contains(address.site) || Places.bankSites.contains(address.site) { return nil }
        // Naming an impostor, perhaps by pasting its link, does not make it the real one.
        if let hit = Self.skeletons[address.skeleton] { return hit }
        if scene.user.namedSites.contains(address.site) { return nil }
        for site in scene.user.namedSites where WebAddress.skeleton(site) == address.skeleton { return site }
        // "paypal.com.account.example": the real name is only a label of somebody else's site.
        let labels = "." + address.host + "."
        if let hit = Self.wellKnown.union(scene.user.namedSites).first(where: { labels.contains("." + $0 + ".") }) { return hit }
        // Letters from two alphabets in one name have no honest use.
        let scripts = Set(address.name.unicodeScalars.compactMap { u -> Int? in
            switch u.value { case 0x61...0x7A: 0; case 0x370...0x3FF: 1; case 0x400...0x52F: 2; case 0x530...0x58F: 3; default: nil }
        })
        return scripts.count > 1 ? WebAddress.skeleton(address.site) : nil
    }

    private static let searchHosts: Set<String> = ["www.google.com", "google.com", "www.bing.com", "duckduckgo.com", "search.brave.com", "www.ecosia.org", "search.yahoo.com", "www.startpage.com", "yandex.ru", "www.baidu.com", "search.naver.com"]
    private static let searchPaths: Set<String> = ["/", "/search", "/s", "/maps", "/search/"]
    /// Sites on which strangers publish under the site's own name.
    private static let anyoneCanPublish: Set<String> = ["docs.google.com", "sites.google.com", "script.google.com", "drive.google.com", "forms.gle", "gist.github.com", "raw.githubusercontent.com"]
    private static let wellKnown: Set<String> = [
        "google.com", "bing.com", "duckduckgo.com", "ecosia.org", "yahoo.com", "wikipedia.org", "youtube.com", "apple.com", "icloud.com", "microsoft.com", "live.com", "office.com", "outlook.com",
        "amazon.com", "amazon.de", "amazon.co.uk", "amazon.fr", "amazon.es", "amazon.it", "amazon.co.jp", "ebay.com", "github.com", "gitlab.com", "stackoverflow.com", "reddit.com", "x.com", "twitter.com",
        "facebook.com", "instagram.com", "whatsapp.com", "linkedin.com", "netflix.com", "spotify.com", "openstreetmap.org", "booking.com", "airbnb.com", "tripadvisor.com", "imdb.com",
        "nytimes.com", "bbc.com", "bbc.co.uk", "cnn.com", "theguardian.com", "dropbox.com", "notion.so", "slack.com", "zoom.us", "paypal.com", "openai.com", "anthropic.com", "claude.ai",
    ]
    private static let skeletons = Dictionary(wellKnown.union(Places.bankSites).map { (WebAddress.skeleton($0), $0) }) { a, _ in a }
}
