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

    /// Whether this page belongs to a hidden site. Also when another scheme is wrapped around it, as in "view-source:https://bank.example".
    public static func contain(_ address: String, _ sites: Set<String>) -> Bool {
        guard !sites.isEmpty, let start = address.range(of: "https?://", options: [.regularExpression, .caseInsensitive])?.lowerBound, let host = host(String(address[start...])) else { return false }
        return sites.contains { host == $0 || host.hasSuffix("." + $0) }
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
        screen.screenshot = nil
        for i in screen.elements.indices { (screen.elements[i].label, screen.elements[i].value, screen.elements[i].hints) = ("", nil, []) }
        return .observation(screen)
    }
}
