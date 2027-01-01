import Foundation
import OpenDiveCore

/// Steps in words for a person. A name from the screen is cleaned, cut short and quoted.
enum Words {
    /// While it happens, for the bar: "Writing in Mail" (F-20).
    static func now(_ step: RunnerEvent.Step) -> String {
        let app = name(step.app.name), place = app.isEmpty ? "" : " in \(app)"
        return switch step.action {
        case .click: "Pressing " + (quoted(step.label) ?? "a control") + place
        case .hover: "Pointing" + place
        case .drag: "Moving something" + place
        case .scroll: "Scrolling" + place
        case .type, .setValue: "Writing" + place
        case .key(let key, let modifiers): modifiers.isDisjoint(with: [.command, .control]) && key.isText ? "Writing" + place : "Using the keyboard" + place
        case .openApp(let app): "Opening \(name(app))"
        case .openURL(let url): "Opening \(name(url.host ?? "a page"))"
        case .wait: "Waiting"
        }
    }

    /// Afterwards, for the log and the memory. Never what was typed: only how much.
    static func done(_ action: Action, on label: String?) -> String {
        let into = quoted(label).map { " in \($0)" } ?? ""
        return switch action {
        case .click(_, let button, let count, _): (button == .right ? "Opened the menu of " : count > 1 ? "Double-clicked " : "Pressed ") + (quoted(label) ?? "a control")
        case .hover: "Pointed at " + (quoted(label) ?? "a spot")
        case .drag: "Dragged " + (quoted(label) ?? "something")
        case .scroll: "Scrolled"
        case .type(let text, _): "Wrote \(characters(text))\(into)"
        case .setValue(_, let text): "Set \(quoted(label) ?? "a field") to \(characters(text))"
        case .key(let key, let modifiers): modifiers.isDisjoint(with: [.command, .control]) && key.isText ? "Wrote 1 character" : "Pressed \(modifiers.words)\(key.name)"
        case .openApp(let app): "Opened \(name(app))"
        case .openURL(let url): "Opened \(name(url.host ?? "a page"))"
        case .wait: "Waited"
        }
    }

    static func outcome(_ outcome: StepOutcome) -> String {
        switch outcome {
        case .verified: "Done"
        case .changed(let effect): effect.isCertain ? "Done" : "Something changed"
        case .unverified: "No effect seen"
        case .interrupted: "Interrupted, part of it may have happened"
        case .refused(let why): "Refused: \(why)"
        case .failed(let why): "Failed: \(why)"
        }
    }

    static func ending(_ result: TaskResult) -> String {
        switch result {
        case .completed(let summary): summary.isEmpty ? "Done" : AnswerText.beginsWithNo(summary) ? "Answered: \(summary)" : "Done: \(summary)"
        case .stopped: "Stopped by the user"
        case .stalled(let why): "Gave up: \(why)"
        case .limitReached(let which): "Ended: \(which) reached"
        case .failed(let why): "Failed: \(why)"
        }
    }

    /// Errors begin in the middle of a sentence, because most end up inside one.
    static func sentence(_ text: String) -> String {
        let text = text.prefix(1).uppercased() + text.dropFirst()
        return text.last.map { ".!?".contains($0) } ?? true ? text : text + "."
    }

    private static func name(_ text: String) -> String { ScreenText.clean(text, limit: 30) }
    private static func quoted(_ label: String?) -> String? { label.map(name).flatMap { $0.isEmpty ? nil : "“\($0)”" } }
    private static func characters(_ text: String) -> String { text.count == 1 ? "1 character" : "\(text.count) characters" }

    /// "No actions", "don't click anything", "without doing anything": the person wants an answer and nothing touched.
    /// "Do nothing else" and the like only limit a task, and a "no" about one thing ("don't send it") is left to the model.
    static func forbidsActing(_ sentence: String) -> Bool {
        let text = ScreenText.clean(sentence).replacingOccurrences(of: "’", with: "'").lowercased()
        let thing = #/(?:act\b|acting\b|(?:do|doing|click|clicking|touch|touching|change|changing|press|pressing|open|opening) (?:on )?anything\b|(?:take|taking|perform|performing) (?:any )?actions?\b)(?! else| more| other| further)/#
        return text.contains(#/\bno (?:actions?|clicks?|clicking)\b(?! else| other| more| further)/#)
            || text.contains(#/\b(?:take|taking|perform|performing) no actions?\b(?! else| other| more| further)/#)
            || text.contains(#/\bdo nothing\b(?! else| more| other| further| but| except)/#)
            || text.matches(of: #/\b(?:do not|don't|dont|never|without) /#).contains { text[$0.range.upperBound...].prefixMatch(of: thing) != nil }
    }

    /// A spoken answer to a question, when it is nothing but a yes or a no. "OK, no" is a no.
    static func answer(_ sentence: String) -> Bool? {
        let words = ScreenText.clean(sentence, limit: 60).replacingOccurrences(of: "’", with: "'").lowercased().split { !$0.isLetter && $0 != "'" }.map(String.init)
        let no: Set = ["no", "nope", "don't", "not"], yes: Set = ["yes", "yeah", "yep", "sure", "ok", "okay", "allow", "approve", "approved", "ahead", "do"]
        let others: Set = ["please", "thanks", "thank", "you", "it", "that", "this", "go", "always"]
        guard words.allSatisfy({ no.contains($0) || yes.contains($0) || others.contains($0) }) else { return nil }
        return words.contains(where: no.contains) ? false : words.contains(where: yes.contains) ? true : nil
    }

    /// How a task ended, for the ear. A stop needs no words: the person did that.
    static func aloud(_ result: TaskResult) -> String? {
        switch result {
        case .completed(let text): text.isEmpty ? "Done." : aloud(text)
        case .stopped: nil
        case .stalled, .limitReached, .failed: aloud("I could not finish that. " + ending(result) + ".")
        }
    }

    static func aloud(_ request: ApprovalRequest) -> String { aloud("I need your OK. This step \(request.risk.reason)" + (quoted(request.targetLabel).map { ", at \($0)" } ?? "") + ".") }

    /// Short enough to listen to.
    static func aloud(_ text: String) -> String {
        let text = ScreenText.clean(Markdown(AnswerText.clean(text)).opening)
        guard text.count > 240 else { return text }
        let start = text.prefix(240)
        return start.lastIndex(where: ".!?".contains).map { String(start[...$0]) } ?? start + "…"
    }
}

extension Key {
    fileprivate var isText: Bool { if case .character = self { true } else { self == .space } }
}

extension Modifiers {
    fileprivate var words: String {
        [(Modifiers.command, "Command"), (.control, "Control"), (.option, "Option"), (.shift, "Shift")].filter { contains($0.0) }.map { $0.1 + "-" }.joined()
    }
}

extension RunnerEvent.Step {
    /// For the overlay's cursor. Nil when it has no place, such as opening an app.
    func cursor(_ number: Int) -> SessionState.Cursor? {
        let gesture: SessionState.Cursor.Gesture = switch action {
        case .click: .press
        case .type, .setValue, .key: .type
        case .scroll: .scroll
        case .drag: .drag
        case .hover, .openApp, .openURL, .wait: .move
        }
        return at.map { .init(at: $0.center, gesture: gesture, step: number) }
    }
}
