import Foundation

/// How much control the person has given us. From macOS 27.3 they can allow chosen apps only.
public enum ControlAccess: Sendable, Hashable, CaseIterable {
    case none
    /// Chosen apps: accessibility actions and keys sent to those apps. Clicks, and anything sent to
    /// the session as a whole, vanish without an error.
    case scoped
    case full
    /// The system's answers contradict each other, which happens until a relaunch. Treated like `scoped`.
    case unknown

    /// - trusted: `AXIsProcessTrusted`, which is true as soon as one app is allowed.
    /// - trustedForAll: the same question about every app. Nil before 27.3, where it does not exist.
    /// - canPost: `CGPreflightPostEventAccess`.
    public init(trusted: Bool, trustedForAll: Bool?, canPost: Bool) {
        self = switch (trusted, trustedForAll, canPost) {
        case (false, _, _): .none
        case (true, true?, true), (true, nil, true): .full
        case (true, false?, false): .scoped
        default: .unknown
        }
    }
}

/// One step of typing.
public enum TypingUnit: Hashable, Sendable {
    case text(String)
    /// Return and Tab do things, so they have to be keys.
    case key(Key)

    /// macOS carries at most 20 UTF-16 units per key event. Characters stay whole, unless one alone is longer.
    /// `keepsBreaks` treats line breaks and tabs as text, for fields that take text without keys.
    public static func split(_ text: String, limit: Int = 16, keepsBreaks: Bool = false) -> [TypingUnit] {
        var out: [TypingUnit] = [], run = ""
        func flush() { if !run.isEmpty { out.append(.text(run)); run = "" } }
        for c in text {
            if !keepsBreaks, c.isNewline || c == "\t" { flush(); out.append(.key(c == "\t" ? .tab : .enter)); continue }
            if run.utf16.count + c.utf16.count > limit { flush() }
            guard c.utf16.count > limit else { run.append(c); continue }
            for scalar in c.unicodeScalars {
                if run.utf16.count + scalar.utf16.count > limit { flush() }
                run.unicodeScalars.append(scalar)
            }
            flush()
        }
        flush()
        return out
    }
}

/// An installed or running app, under every name a person might use for it.
public struct AppCandidate: Hashable, Sendable {
    public var names: [String], bundleID: String, url: URL
    public init(names: [String], bundleID: String, url: URL) { self.names = names; self.bundleID = bundleID; self.url = url }

    public enum Match: Hashable, Sendable { case none, one(AppCandidate), several([String]) }

    /// The bundle ID, then the exact name, then a match that ignores case and accents, then how people say and mishear it: "vs code",
    /// "chrome", "text edit", "safary". Two different apps under one name are never guessed between. An app that keeps secrets has
    /// to be called by its name.
    public static func find(_ wanted: String, in apps: [AppCandidate]) -> Match {
        let wanted = wanted.hasSuffix(".app") ? String(wanted.dropLast(4)) : wanted
        if let exact = apps.first(where: { $0.bundleID == wanted }) { return .one(exact) }
        let key = ScreenText.matchKey(wanted)
        for isMatch in [{ $0.names.contains(wanted) }, { ([$0.bundleID] + $0.names).contains { ScreenText.matchKey($0) == key } },
                        { !$0.keepsSecrets && $0.names.contains { SpokenName(key).means(SpokenName(ScreenText.matchKey($0))) } },
                        { !$0.keepsSecrets && $0.names.contains { SpokenName(key).soundsLike(SpokenName(ScreenText.matchKey($0))) } }] as [(AppCandidate) -> Bool] {
            var hits: [AppCandidate] = []
            for app in apps where isMatch(app) && !hits.contains(where: { $0.bundleID == app.bundleID }) { hits.append(app) }
            if hits.count > 1 { return .several(hits.map(\.bundleID)) }
            if let hit = hits.first { return .one(hit) }
        }
        return .none
    }

    private var keepsSecrets: Bool { ([bundleID] + names).contains(where: Places.isSecretStore) }
}

/// A name as somebody says it, against the one that stands on the app.
private struct SpokenName {
    let words: [Substring], letters: [Character]
    init(_ key: String) {
        words = key.split { !$0.isLetter && !$0.isNumber }
        letters = Array(words.joined())
    }

    /// The same without spaces, all of the words of a longer name, or its beginning in initials.
    func means(_ app: SpokenName) -> Bool {
        guard !words.isEmpty else { return false }
        if letters == app.letters || String(letters) == "systempreferences" && String(app.letters) == "systemsettings" { return true }
        if words.contains(where: { $0.count > 2 }), words.count < app.words.count, words.allSatisfy(app.words.contains) { return true }
        return app.words.count > 2 && (2..<app.words.count).contains { n in
            Array((app.words.prefix(n).compactMap(\.first).map(String.init) + app.words.dropFirst(n).map(String.init)).joined()) == letters
        }
    }

    /// One wrong letter in five, two in nine. The first one is hardly ever misheard, and "Mail" is not "Maps".
    func soundsLike(_ app: SpokenName) -> Bool {
        let most = letters.count < 5 ? 0 : letters.count < 9 ? 1 : 2
        guard most > 0, letters.first == app.letters.first, abs(letters.count - app.letters.count) <= most else { return false }
        var last = Array(0...app.letters.count)
        for (i, a) in letters.enumerated() {
            var now = [i + 1]
            for (j, b) in app.letters.enumerated() { now.append(min(last[j] + (a == b ? 0 : 1), last[j + 1] + 1, now[j] + 1)) }
            last = now
        }
        return last[app.letters.count] <= most
    }
}
