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

    /// The bundle ID, then the exact name, then a match that ignores case and accents. Two different apps
    /// under one name are never guessed between.
    public static func find(_ wanted: String, in apps: [AppCandidate]) -> Match {
        let wanted = wanted.hasSuffix(".app") ? String(wanted.dropLast(4)) : wanted
        if let exact = apps.first(where: { $0.bundleID == wanted }) { return .one(exact) }
        let key = ScreenText.matchKey(wanted)
        for isMatch in [{ $0.names.contains(wanted) }, { ([$0.bundleID] + $0.names).contains { ScreenText.matchKey($0) == key } }] as [(AppCandidate) -> Bool] {
            var hits: [AppCandidate] = []
            for app in apps where isMatch(app) && !hits.contains(where: { $0.bundleID == app.bundleID }) { hits.append(app) }
            if hits.count > 1 { return .several(hits.map(\.bundleID)) }
            if let hit = hits.first { return .one(hit) }
        }
        return .none
    }
}
