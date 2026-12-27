import Foundation

/// What was seen to work in this task and what was not, held against the words the model wants to end it with.
///
/// Costs no call of its own: only a summary that seems to contradict the last step is sent back, once, and the model
/// decides again with the newest screen before it. It compares "was something not done?" and nothing finer, so it does
/// not catch a summary that is wrong about details, one that mixes true and false, or a denial in a language that is
/// not listed. The note names no control, because names come from the screen and a note is trusted.
struct Ledger: Sendable {
    private var worked = 0
    private var last: (action: Action, outcome: StepOutcome)?
    private var hasDoubted = false
    /// Whether any step of this task may have put words anywhere.
    private var hasWritten = false
    private var checked: [FileMove] = []

    mutating func note(_ action: Action, _ outcome: StepOutcome) {
        hasWritten = hasWritten || action.mayWrite && outcome.mayHaveHappened
        guard !action.isPassive else { return }
        if outcome.worked { worked += 1 }
        last = (action, outcome)
    }

    /// The effect of the last step came later than we waited for it.
    mutating func sawLateEffect() {
        guard let last, last.outcome == .unverified else { return }
        self.last = (last.action, .verified)
        worked += 1
    }

    /// What to tell the model instead of accepting its summary. Nil when nothing speaks against it.
    mutating func doubt(_ summary: String) -> String? {
        guard !hasDoubted, let why = objection(to: summary) else { return nil }
        hasDoubted = true
        let once = last?.outcome == .unverified && last?.action.mayActWithoutTrace == true ? " Do not do the same step again only to be sure." : ""
        return "Not finished yet. \(why) Check on the newest screen what is really there now. If something is left to do, do it.\(once) Then finish with a summary that says exactly what was done and what was not."
    }

    /// What speaks against these words.
    func objection(to summary: String) -> String? {
        // Single words say much about one sentence and nothing about a page: "not" and "written" are in every long answer.
        let isLong = summary.count > Self.long
        guard let last else { return Self.claimsDeed(summary) ? "Your answer says that you did something, but no step of this task did anything." : nil }
        let denies = Self.denies(summary)
        // After a click that hit something else "not done" is the truth.
        let isSure = if case .changed(let effect) = last.outcome { effect.isCertain } else { true }
        let why: String
        switch last.outcome {
        case .verified where denies && !isLong && isSure, .changed where denies && !isLong && isSure:
            why = "Your summary says that something was not done, but your last step (\(last.action.kind)) was seen to work\(worked > 1 ? ", like \(worked - 1) before it" : "")."
        case .unverified where !denies: why = "Your last step (\(last.action.kind)) was sent, but nobody saw it have any effect, and your summary does not say so."
        case .refused where !denies: why = "Your summary does not say so, but your last step (\(last.action.kind)) was refused and was not done."
        case .failed where !denies: why = "Your summary does not say so, but your last step (\(last.action.kind)) failed and was not done."
        case .interrupted where !denies: why = "Your summary does not say so, but your last step (\(last.action.kind)) was interrupted, and only part of it may have happened."
        // A document of an earlier task came back with the right words in it, and the model took them for its own work.
        case _ where !hasWritten && (isLong ? Self.claimsDeed(summary, Self.writing) : Self.claimsWriting(summary)):
            why = Self.nothingWritten
        default: return nil
        }
        return why
    }
    private static let nothingWritten = "Your summary says that you wrote something, but no step of this task typed or pasted anything. What stands there was there before."

    private static let long = 240

    /// "I sent it", "I've already typed". In English, like the answers our prompt asks for.
    private static func claimsDeed(_ text: String, _ deeds: Set<String> = deeds) -> Bool {
        text.lowercased().replacing("’", with: "'").matches(of: #/\bi(?:'ve| have)? (?:(?:just|now|also|already|successfully) )?([a-z]+)/#).contains { deeds.contains(String($0.output.1)) }
    }
    private static let deeds: Set<String> = [
        "sent", "typed", "wrote", "written", "pasted", "entered", "clicked", "pressed", "deleted", "removed", "moved", "saved", "created", "added", "renamed", "replied", "posted", "paid", "bought", "ordered", "booked", "changed", "filled", "submitted", "uploaded", "downloaded", "installed",
    ]

    /// Whether these few words only say what comes next, such as "I'll open Mail now." In English, like our prompt: any other
    /// language ends the task with words the person can read.
    static func announces(_ text: String) -> Bool {
        guard text.count < 240, !text.contains("?") else { return false }
        let text = text.lowercased().replacing("’", with: "'")
        // The last sentence counts: "The window is open. Now I'll click Save."
        let sentence = text.split(whereSeparator: { ".!\n".contains($0) }).last { !$0.allSatisfy(\.isWhitespace) }?.trimmingCharacters(in: .whitespaces) ?? text
        return sentence.contains(#/^(?:ok(?:ay)?,? |now,? |first,? |next,? |then,? |so,? )*(?:i'll |i will |i'm going to |i am going to |let me (?!know)|let's |opening |clicking |looking |checking |searching |scrolling |typing )/#)
    }

    /// Files moved by us have to be compared with what was asked before anybody says "done": a folder that was chosen as well
    /// once went along, and the task ended as a success. Once for every state the files are in, and without their names, which
    /// stand on the screen.
    mutating func question(_ moves: [FileMove]) -> String? {
        guard !moves.isEmpty, moves != checked else { return nil }
        checked = moves
        return "Not finished yet. The newest screen lists under \"moved in this task\" what your steps really moved, and where it is now, as read from the disk. Compare it, item by item, with what the user asked for: is everything there, in the right place, and did nothing go along that should have stayed? Lines that begin with \"look closely\" are often a mistake. If something is wrong or left, put it right. Then finish with a summary that says only what is true."
    }

    /// Whether it says that words were written now. "Already" says that they were not.
    private static func claimsWriting(_ text: String) -> Bool {
        let words = Set(text.lowercased().split { !$0.isLetter }.map(String.init))
        return !words.isDisjoint(with: writing) && words.isDisjoint(with: earlier)
    }

    private static let writing: Set<String> = [
        "wrote", "written", "typed", "pasted", "geschrieben", "getippt", "eingegeben", "écrit", "saisi", "tapé", "escrito", "escribí", "tecleado", "scritto", "digitato", "escrevi", "digitei", "geschreven", "getypt",
    ]
    private static let earlier: Set<String> = ["already", "bereits", "schon", "déjà", "ya", "già", "já", "reeds"]

    /// Whether it says that something did not happen.
    private static func denies(_ text: String) -> Bool {
        let words = Set(text.lowercased().replacing("’", with: "'").split { !$0.isLetter && $0 != "'" }.map(String.init))
        return !words.isDisjoint(with: denials) || words.contains { $0.hasSuffix("n't") }
    }

    private static let denials: Set<String> = [
        "not", "no", "nothing", "none", "never", "cannot", "unable", "failed", "fails", "without", "refused", "declined", "denied", "cancelled", "canceled", "stop", "stopping", "stopped", "stuck", "unsuccessful", "unfortunately", "error",
        "nicht", "nichts", "kein", "keine", "keinen", "abgelehnt", "pas", "rien", "aucun", "aucune", "jamais", "nada", "ningún", "ninguna", "non", "niente", "nessun", "nessuna", "não", "niet", "niets", "geen",
    ]
}

extension StepOutcome {
    /// Not refused, and not failed before anything was sent.
    fileprivate var mayHaveHappened: Bool { switch self { case .verified, .changed, .unverified, .interrupted: true; case .refused, .failed: false } }
}

extension Action {
    /// A key may paste, and a click may press "Paste" or insert a template. Opening something or scrolling writes nothing.
    fileprivate var mayWrite: Bool { switch self { case .type, .setValue, .key, .click, .drag: true; case .hover, .scroll, .openApp, .openURL, .wait: false } }

    /// Changes nothing the person would want to hear about at the end.
    fileprivate var isPassive: Bool { if case .scroll = self { true } else { isIdle } }

    fileprivate var kind: String {
        switch self {
        case .click: "a click"
        case .hover: "pointing at something"
        case .drag: "a drag"
        case .scroll: "scrolling"
        case .type: "typing"
        case .setValue: "setting a value"
        case .key: "a key press"
        case .openApp: "opening an app"
        case .openURL: "opening a page"
        case .wait: "waiting"
        }
    }
}
