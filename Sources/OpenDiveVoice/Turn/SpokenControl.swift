import OpenDiveCore

/// What acts while the person is still speaking. Both only hold the agent back, so a wrong one costs a moment. Anything
/// that makes it do something waits for the end of the sentence.
public enum SpokenControl: Sendable, Hashable {
    case pause, stop

    /// Whether the sentence begins with one of the two: "stop", "no, stop it", "wait, the second one". "Stop" anywhere
    /// among such words wins. "Don't stop" and "the bus stop" are none.
    init?(_ sentence: String) { guard let found = Self.read(sentence).control else { return nil }; self = found }

    /// Whether it is about what the agent does, also with words that do not act by themselves.
    static func steers(_ sentence: String) -> Bool {
        let words = sentence.lowercased().split { !$0.isLetter }.map(String.init)
        return Self(sentence) != nil || !Set(words).isDisjoint(with: ["cancel", "stop", "abort", "pause", "resume", "continue", "undo", "wait"])
    }

    /// Whether the sentence says anything besides.
    static func isAlone(_ sentence: String) -> Bool { let read = Self.read(sentence); return read.control != nil && read.isAll }

    private static let before: Set<String> = ["no", "oh", "hey", "ok", "okay", "please", "um", "uh", "ah", "well", "just", "now", "yes", "yeah"]
    private static let after: Set<String> = ["it", "that", "this", "there", "right", "everything", "a", "one", "second", "minute", "moment", "sec", "for"]

    private static func read(_ sentence: String) -> (control: Self?, isAll: Bool) {
        var words = ScreenText.clean(sentence, limit: 400).lowercased().split { !$0.isLetter && !$0.isNumber && !"'’".contains($0) }.map(String.init)
        let name = Brand.name.lowercased().split(separator: " ").map(String.init)
        var found: Self?
        while let word = words.first {
            switch word {
            case "stop", "abort": return (.stop, words.allSatisfy { ["stop", "abort"].contains($0) || before.contains($0) || after.contains($0) })
            case "wait", "pause": found = .pause; words.removeFirst()
            case "hold" where words.dropFirst().first == "on", "hang" where words.dropFirst().first == "on": found = .pause; words.removeFirst(2)
            case _ where before.contains(word) || found != nil && after.contains(word): words.removeFirst()
            case _ where found == nil && words.starts(with: name): words.removeFirst(name.count)
            default: return (found, false)
            }
        }
        return (found, true)
    }
}
