import Foundation
import OpenDiveCore

/// One round of a task: what was sent, what the model answered, and what came of it.
struct Exchange: Sendable {
    /// The person's words and our own notes since the last round. Trusted, unlike the screen.
    var before: [String] = []
    var screen: Snapshot
    var reply: ProviderTurn?
    var said: [String] = []
    var results: [(action: Action, outcome: StepOutcome)] = []

    static func list(from history: [HistoryItem]) -> [Exchange] {
        var all: [Exchange] = [], before: [String] = []
        for item in history {
            let last = all.indices.last
            switch item {
            case .user(let s): before.append("User: \(s)")
            case .note(let s): before.append("Note: \(s)")
            case .observation(let screen):
                all.append(Exchange(before: before, screen: screen))
                before = []
            case .modelTurn(let turn): if let last { all[last].reply = turn }
            case .assistantText(let s): if let last { all[last].said.append(s) }
            case .result(let action, let outcome): if let last { all[last].results.append((action, outcome)) }
            }
        }
        return all
    }

    /// For a reply this format cannot replay: another model's, or one cut off before it said anything.
    var retold: String {
        let steps = results.map { "- \($0.action.retold(on: screen)): \(Prompt.result(of: $0.outcome, $0.action))" }
        let lines = (said.isEmpty ? [] : [said.joined()]) + (steps.isEmpty ? [] : ["Steps taken:"] + steps)
        return lines.isEmpty ? "(The turn was interrupted before anything was decided.)" : lines.joined(separator: "\n")
    }
}

extension Action {
    fileprivate func retold(on screen: Snapshot) -> String {
        let label = target.flatMap { screen.element(for: $0) }.map { " \"\(ScreenText.clean($0.label, limit: 80))\"" } ?? ""
        return switch self {
        case .click: "click" + label
        case .hover: "hover" + label
        case .drag: "drag" + label
        case .scroll: "scroll" + label
        case .type(let text, _): "type \"\(ScreenText.clean(text, limit: 80))\"" + (label.isEmpty ? "" : " into" + label)
        case .setValue(_, let text): "set" + label + " to \"\(ScreenText.clean(text, limit: 80))\""
        case .key(let key, let modifiers): "press \(modifiers.isEmpty ? "" : "\(modifiers.names)+")\(key.name)"
        case .openApp(let name): "open \(name)"
        case .openURL(let url): "open \(url.absoluteString)"
        case .wait: "wait"
        }
    }
}

extension Modifiers {
    fileprivate var names: String {
        [(Modifiers.command, "cmd"), (.control, "ctrl"), (.option, "alt"), (.shift, "shift")].filter { contains($0.0) }.map(\.1).joined(separator: "+")
    }
}

/// A provider's reply as stored in `ProviderTurn`: its own items, untouched, and what we add.
struct StoredReply {
    var items: [JSON] = []
    /// Why the reply as a whole could not be used, told to the model next time.
    var problem: String?

    init() {}
    init?(_ turn: ProviderTurn?, format: String) {
        guard let turn, turn.format == format, let json = JSON(parsing: turn.payload), let items = json["items"]?.array else { return nil }
        self.items = items
        problem = json["problem"]?.string
    }

    func turn(format: String) -> ProviderTurn {
        var json: JSON = ["items": .array(items)]
        json["problem"] = problem.map { .string($0) }
        return ProviderTurn(format: format, payload: json.data)
    }
}

/// What a request adds for one round: how the round before it ended, then the news.
struct Round {
    /// The round before, or nil for the first.
    var previous: Exchange?
    /// Its reply, if this format can replay it.
    var reply: StoredReply?
    /// From the person and from us.
    var trusted: [String]
    /// Not trusted.
    var screen: String
    var shot: Screenshot?, signs: SignSheet?
    var generation: Int

    static func list(_ exchanges: [Exchange], settings: ModelSettings) -> [Round] {
        let firstWhole = settings.limits.firstWholeScreen(exchanges)
        return exchanges.enumerated().map { i, exchange in
            let previous = i > 0 ? exchanges[i - 1] : nil
            let reply = StoredReply(previous?.reply, format: settings.id)
            return Round(previous: previous, reply: reply, trusted: (reply?.problem.map { ["Note: \($0)."] } ?? []) + exchange.before,
                         screen: i < firstWhole ? Prompt.oldScreen : Prompt.screen(exchange.screen), shot: i < firstWhole ? nil : exchange.screen.screenshot, signs: i < firstWhole ? nil : exchange.screen.signs,
                         generation: exchange.screen.generation)
        }
    }
}

/// Hands out what to tell the model about each of its calls when a turn is replayed. Results match
/// actions by position, and decoding is repeatable, so nothing needs to be stored with the call.
struct Answers {
    struct Answer {
        var text: String, isError = false
        /// Every step was carried out, so whatever warning it had was approved by the person.
        var wasApproved = false
    }
    private var results: ArraySlice<(action: Action, outcome: StepOutcome)>
    private var wentWrong = false

    init(_ exchange: Exchange) { results = exchange.results[...] }

    mutating func answer(_ decisions: [Decision]) -> Answer {
        let steps = decisions.count { if case .action = $0 { true } else { false } }
        var done = 0, hasShown = false, told: [String] = []
        var before: String { done > 0 ? "\(done) of \(steps) steps were done, then: " : "" }
        for decision in decisions {
            switch decision {
            case .look: continue
            case .show: hasShown = true
            case .finish: return Answer(text: "Not finished yet. See the newest screen.")
            case .reject(let why):
                wentWrong = true
                return Answer(text: before + "Not executed: \(why).", isError: true)
            case .action:
                guard let result = results.popFirst() else { break }
                if result.outcome.worked {
                    done += 1
                    if case .changed = result.outcome { told.append(Prompt.result(of: result.outcome, result.action)) }
                    continue
                }
                wentWrong = true
                let wasSent = result.outcome == .unverified || result.outcome == .interrupted
                return Answer(text: before + Prompt.result(of: result.outcome, result.action), isError: !wasSent, wasApproved: wasSent)
            }
        }
        if steps == 0 { return Answer(text: hasShown ? "Shown to the user." : "The newest screen follows.") }
        if done == steps { return Answer(text: told.isEmpty ? Prompt.result(of: .verified, .wait(milliseconds: 0)) : told.joined(separator: " "), wasApproved: true) }
        if done > 0 { return Answer(text: "Only \(done) of \(steps) steps were done. The turn was cut short.", isError: true) }
        return Answer(text: wentWrong ? Prompt.skipped : Prompt.cutShort, isError: true)
    }
}

/// Which old screens to leave out so that a request fits a provider's limits. Drops them in blocks, not
/// one by one, because every change to an old message empties the provider's cache.
struct HistoryLimits: Sendable, Hashable {
    /// Nil means no limit.
    var images: Int?, tokens: Int?

    /// Rounds before this index are sent without their screen. Looks only at the past, so an answer once
    /// given for a round stays the same as the task grows.
    func firstWholeScreen(_ exchanges: [Exchange]) -> Int { cut(exchanges).first }

    /// Also the round whose request was the first to leave those screens out. Replies before it answered a longer history.
    func cut(_ exchanges: [Exchange]) -> (first: Int, since: Int) {
        let sizes = tokens == nil ? [] : exchanges.map(\.screen.estimatedTokens)
        var first = 0, since = 0
        func isOver(_ from: Int, _ through: Int) -> Bool {
            if let images, exchanges[from...through].reduce(0, { $0 + ($1.screen.screenshot == nil ? 0 : 1) + ($1.screen.signs == nil ? 0 : 1) }) > images { return true }
            if let tokens, sizes[from...through].reduce(0, +) > tokens { return true }
            return false
        }
        for i in exchanges.indices where isOver(first, i) {
            // Keep the newer half, and always the newest.
            since = i
            first = min(i, first + (i - first + 2) / 2)
            while first < i, isOver(first, i) { first += 1 }
        }
        return (first, since)
    }
}

extension Snapshot {
    /// Rough on purpose: only for limits and for a first guess at the cost.
    var estimatedTokens: Int {
        let image = [screenshot?.viewport.image, signs?.size].compactMap(\.self).reduce(0) { $0 + Int($1.width * $1.height / 800) }
        // Tables full of numbers have half as many letters to a token as prose.
        return outline().utf8.count * 2 / 5 + image
    }
}
