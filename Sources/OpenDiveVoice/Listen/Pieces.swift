/// Puts a sentence together from what an engine reports. Some report the whole sentence each time, and some begin anew after
/// every pause and mark where: then the words before the pause would be lost.
public struct Pieces: Sendable {
    private var done = ""
    public init() {}

    /// The whole sentence so far. `isSettled`: this part of it will not change any more, and the next report may begin after it.
    public mutating func add(_ text: String, isSettled: Bool) -> String {
        let text = text.trimmingCharacters(where: \.isWhitespace)
        let whole = done.isEmpty || Self.key(text).hasPrefix(Self.key(done)) ? text : text.isEmpty ? done : done + " " + text
        if isSettled { done = whole }
        return whole
    }

    private static func key(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }) }
}

private extension String {
    func trimmingCharacters(where isExtra: (Character) -> Bool) -> String {
        var s = self[...]
        while let c = s.first, isExtra(c) { s.removeFirst() }
        while let c = s.last, isExtra(c) { s.removeLast() }
        return String(s)
    }
}
