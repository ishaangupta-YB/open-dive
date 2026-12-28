import Foundation

/// Which web pages the person keeps to themselves, by host.
public enum HiddenSites {
    /// The host in what a person typed: "https://www.bank.example/x", "Bank.example", "*.bank.example".
    public static func host(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "*.", with: "")
        guard !text.isEmpty else { return nil }
        // Names in other alphabets become what pages report: "xn--mnchen-3ya.de".
        let host = URLComponents(string: text.contains("://") ? text : "https://" + text)?.encodedHost?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return host.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Whether this page belongs to a hidden site. "www.bank.example" stands for the whole of bank.example.
    public static func contain(_ address: String, _ sites: Set<String>) -> Bool {
        guard !sites.isEmpty, let host = page(address) else { return false }
        return sites.contains { site in
            let whole = site.hasPrefix("www.") && site.dropFirst(4).contains(".") ? String(site.dropFirst(4)) : site
            return host == whole || host.hasSuffix("." + whole)
        }
    }

    /// The host of a page, also when another scheme is wrapped around it: "view-source:https://bank.example", or encoded in
    /// the reader of Firefox and Edge, "about:reader?url=https%3A%2F%2Fbank.example". Only the part up to the path is
    /// looked at, because the page chooses the rest.
    private static func page(_ address: String) -> String? {
        func start(_ text: String) -> Range<String.Index>? { text.range(of: "https?://", options: [.regularExpression, .caseInsensitive]) }
        if let found = start(address) { return host("https://" + address[found.upperBound...].prefix { !"/\\?#".contains($0) }) }
        guard let encoded = address.range(of: "https?%3A%2F%2F", options: [.regularExpression, .caseInsensitive]) else { return nil }
        let rest = address[encoded.upperBound...].prefix { !"/\\?#&".contains($0) }
        return page("https://" + (rest.removingPercentEncoding ?? String(rest)))
    }
}

extension Preferences {
    /// Whether this app or page is on the person's own lists.
    public func hides(_ app: AppInfo) -> Bool {
        excludedApps.contains(app.bundleID) || app.url.map { HiddenSites.contain($0, Set(excludedSites.compactMap(HiddenSites.host))) } ?? false
    }
}

extension HistoryItem {
    /// The same item without what a screen of something hidden said and showed. Ids and roles stay, because earlier steps
    /// refer to them.
    public func hiding(by preferences: Preferences) -> HistoryItem {
        guard case .observation(var screen) = self, preferences.hides(screen.app) else { return self }
        screen.app = AppInfo(bundleID: "", name: "Something the user keeps private", processID: screen.app.processID, windowID: screen.app.windowID)
        (screen.screenshot, screen.signs) = (nil, nil)
        for i in screen.elements.indices { (screen.elements[i].label, screen.elements[i].value, screen.elements[i].hints) = ("", nil, []) }
        return .observation(screen)
    }
}
