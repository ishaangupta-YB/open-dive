/// Notices the same steps again and again. `RunLimits.maxRevisits` sees it when the screen comes back to what it was. This is for
/// a screen that changes by itself, with a clock, a film or a counter on it, where every round looks new.
///
/// "Next" on ten pages is honest work, so at first it only makes the model think, and ends the task much later.
struct Rounds: Sendable {
    enum Verdict: Equatable { case fine, tell(String), stuck(Int) }

    private var turns: [[String]] = []
    /// How often a round has to come to be mentioned, and to be the end.
    static let told = 5, most = 20

    /// `steps`: what a turn did. One without steps says nothing here.
    mutating func note(_ steps: [String]) -> Verdict {
        guard !steps.isEmpty else { return .fine }
        turns.append(steps)
        // One turn over and over, or two or three in turn.
        for length in 1...3 {
            var same = 0
            for i in stride(from: turns.count - 1, through: length, by: -1) {
                guard turns[i] == turns[i - length] else { break }
                same += 1
            }
            guard same > 0, (same + length).isMultiple(of: length) else { continue }
            let rounds = (same + length) / length
            if same + length >= Self.most, rounds >= 4 { return .stuck(rounds) }
            if rounds == Self.told || rounds == 2 * Self.told {
                return .tell("You have now done the same \(length == 1 ? "step" : "\(length) steps") \(rounds) times in a row. If each time brought something new, go on. If not, it does not work: find another way, or finish and say what is in the way.")
            }
            return .fine // one step over and over is also two and three of them
        }
        return .fine
    }

    mutating func startAnew() { turns = [] }
}

extension Action {
    /// What it does and to what, without the number of the element, which is new when the element is.
    func signature(on screen: Snapshot) -> String {
        func name(_ target: Target?) -> String {
            guard let target else { return "" }
            if let e = screen.element(for: target) { return "\(e.role) \(e.label)" }
            if case .point(let p) = target { return "\(Int(p.x / 8)),\(Int(p.y / 8))" }
            return "?"
        }
        return switch self {
        case .click(let t, let button, let count, let modifiers): "click \(name(t)) \(button) \(count) \(modifiers.rawValue)"
        case .hover: "hover \(name(target))"
        case .drag(let from, let to): "drag \(name(from)) > \(name(to))"
        case .scroll(_, let dx, let dy): "scroll \(name(target)) \(dx) \(dy)"
        case .type(let text, let t): "type \(name(t)) \(text)"
        case .setValue(let id, let text): "set \(name(.element(id))) \(text)"
        case .key(let key, let modifiers): "key \(key) \(modifiers.rawValue)"
        case .openApp(let name): "app \(name)"
        case .openURL(let url): "page \(url.absoluteString)"
        case .wait: "wait"
        }
    }
}
