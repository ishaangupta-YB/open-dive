import OpenDiveCore

/// A voice that is installed on this Mac.
public struct SystemVoice: Sendable, Hashable, Identifiable {
    public enum Quality: Int, Sendable, Hashable, Comparable {
        case compact = 1, enhanced, premium
        public static func < (a: Quality, b: Quality) -> Bool { a.rawValue < b.rawValue }
    }
    public var id: String, name: String
    /// "en-US"
    public var language: String
    public var quality: Quality
    /// A bell, a robot, a joke.
    public var isNovelty: Bool
    public init(id: String, name: String, language: String, quality: Quality = .compact, isNovelty: Bool = false) {
        (self.id, self.name, self.language, self.quality, self.isNovelty) = (id, name, language, quality, isNovelty)
    }

    /// Made for a screen reader at three times the speed of speech, and it sounds like it.
    private var isMechanical: Bool { id.contains(".eloquence.") || id.contains("speech.synthesis.voice") }

    /// The ones worth choosing from, the best first. macOS by itself takes the oldest and smallest voice of the language, also when
    /// a good one has been downloaded.
    public static func ranked(_ all: [SystemVoice], for language: String) -> [SystemVoice] {
        let wanted = language.replacing("_", with: "-"), base = wanted.prefix { $0 != "-" }
        func rank(_ v: SystemVoice) -> (Int, Int, Int) { (v.quality.rawValue, v.language == wanted ? 1 : 0, liked.firstIndex(of: v.name.prefix { $0 != " " }.lowercased()).map { liked.count - $0 } ?? 0) }
        return all.filter { !$0.isNovelty && !$0.isMechanical && $0.language.prefix { $0 != "-" } == base }.sorted { a, b in
            let (x, y) = (rank(a), rank(b))
            return x == y ? a.id < b.id : x > y
        }
    }
    /// Among equals: the usual voice of the language, and not whichever comes first in the alphabet.
    private static let liked = ["ava", "zoe", "evan", "samantha", "serena", "daniel", "rishi", "karen", "moira"]

    /// What to speak with. A chosen one that was removed from the Mac is no reason to be silent.
    public static func choice(_ all: [SystemVoice], for language: String, wanted: String?) -> SystemVoice? { all.first { $0.id == wanted } ?? ranked(all, for: language).first }

    /// Whether a better one is only a download of macOS away.
    public static func lacksGoodOne(_ all: [SystemVoice], for language: String) -> Bool { ranked(all, for: language).first.map { $0.quality == .compact } ?? true }
}

/// The words a transcriber should expect at this moment: at most a few, because a list of words that nobody says turns others into them.
public enum LikelyNames {
    public static let most = 25
    /// `names`: the most likely first. Short words sound like ordinary speech and are left out.
    public static func list(_ names: [String]) -> [String] {
        var seen: Set<String> = [], out: [String] = []
        for name in names {
            let name = ScreenText.clean(name, limit: 40)
            guard name.count >= 4, name.contains(where: \.isLetter), name.split(separator: " ").count <= 3, seen.insert(name.lowercased()).inserted else { continue }
            out.append(name)
            if out.count == most { break }
        }
        return out
    }
}
