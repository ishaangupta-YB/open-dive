import ApplicationServices
import Foundation
import OpenDiveCore

/// What the person does not want seen, on top of what is always private. Everything here answers with yes when it cannot
/// know: a window that cannot be judged stays hidden.
struct ViewingRules: Sendable, Hashable {
    /// Bundle IDs.
    var apps: Set<String> = []
    /// Hosts, lowercase and without a dot in front. Their subdomains count too.
    var sites: Set<String> = []
    var hidesPrivateBrowsing = false
    /// Single windows, by window number.
    var windows: Set<UInt32> = []
    /// The display to work on, by name. Nil follows the window in front.
    var display: String?

    /// Keeps the single windows, which are no preference: they have no name that lasts.
    mutating func take(_ preferences: Preferences) {
        apps = preferences.excludedApps
        sites = Set(preferences.excludedSites.compactMap(HiddenSites.host))
        hidesPrivateBrowsing = preferences.hidesPrivateBrowsing
        display = preferences.display
    }

<<<<<<< HEAD
    /// The host in what a person typed: "https://www.bank.example/x", "Bank.example", "*.bank.example".
    static func host(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "*.", with: "")
        guard !text.isEmpty else { return nil }
        // Names in other alphabets become what pages report: "xn--mnchen-3ya.de".
        let host = URLComponents(string: text.contains("://") ? text : "https://" + text)?.encodedHost?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return host.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Whether this page belongs to a hidden site. Also when another scheme is wrapped around it, as in "view-source:https://bank.example".
    func hides(page address: String) -> Bool {
        guard !sites.isEmpty, let start = address.range(of: "https?://", options: [.regularExpression, .caseInsensitive])?.lowerBound, let host = Self.host(String(address[start...])) else { return false }
        return sites.contains { host == $0 || host.hasSuffix("." + $0) }
    }
=======
    func hides(page address: String) -> Bool { HiddenSites.contain(address, sites) }
>>>>>>> claude/great-shannon-op3dlq

    /// Why this window must stay hidden, in words for the model, or nil. Asked before a window is read, and with `tree`
    /// again afterwards, because Safari only names a page inside it.
    func whyHidden(_ browser: Browser?, _ window: WindowFacts, tree: AXTree.Tree? = nil) -> String? {
        if hidesPrivateBrowsing, let browser {
            guard window.hasAnswered else { return "This window cannot be checked yet, so it is not shown. Wait and look again." }
            if let title = window.title, browser.isPrivate(title: title) { return "This is a private browsing window. The user keeps those hidden: it cannot be read, shown or used." }
        }
        guard !sites.isEmpty else { return nil }
        let pages = [window.page].compactMap { $0 } + (tree?.pages ?? [])
        if pages.contains(where: hides(page:)) { return "This page is on the user's list of hidden sites. It cannot be read, shown or used." }
        // Nobody knows what a browser shows until it names its page, except when its address field is empty.
        if let tree, browser != nil, window.exists, pages.isEmpty, !tree.elements.contains(where: { $0.hints.contains("WEB_BROWSER_ADDRESS_AND_SEARCH_FIELD") && $0.value?.isEmpty ?? true }) {
            return "The address of this page is not known yet, so it is not shown. Wait and look again."
        }
        return nil
    }
}

/// What a window says about itself, which is asked before anything in it.
struct WindowFacts: Sendable {
    var title: String?
    /// Chromium names the page here at once, long before its elements can be read. Safari does not.
    var page: String?
    var hasAnswered = true
    /// A browser without a window has nothing to hide, and its menu is how to get one.
    var exists = false

    init() {}

    init(_ window: AXUIElement, needsPage: Bool) {
        exists = true
        var value: CFTypeRef?
        hasAnswered = AXUIElementCopyAttributeValue(window, "AXTitle" as CFString, &value) != .cannotComplete
        title = value as? String
        if needsPage { page = AXTree.copy(window, "AXDocument") as? String }
    }
}
