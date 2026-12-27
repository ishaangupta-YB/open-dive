import Foundation

/// What the agent said in one task, in its parts. A remark is what it says before it does something, and stands in a list
/// that opens on request. The answer is what the person asked for: words are only ever added at its end, so a line that
/// was read once never changes.
public struct Reply: Sendable, Hashable {
    public private(set) var remarks: [String] = []
    /// Our own words on why it could not go on better, such as that the stronger model has no key. Also among the remarks.
    public private(set) var notice: String?
    /// In Markdown, cleaned.
    public private(set) var answer = ""
    /// Nothing more comes in this task.
    public private(set) var isComplete = false

    public init() {}
    /// A finished one, for windows and their tests.
    public init(answer: String, remarks: [String] = [], isComplete: Bool = true) {
        self.answer = AnswerText.clean(answer)
        self.remarks = remarks
        self.isComplete = isComplete
    }

    public var isEmpty: Bool { answer.isEmpty && remarks.isEmpty }
    static let mostRemarks = 100

    public mutating func remark(_ text: String) {
        let text = ScreenText.clean(text, limit: 600)
        guard !text.isEmpty, text != remarks.last else { return }
        remarks.append(text)
        remarks.removeFirst(max(0, remarks.count - Self.mostRemarks))
    }

    public mutating func explain(_ text: String) {
        remark(text)
        notice = remarks.last
    }

    /// The next piece of an answer that is still being written.
    public mutating func grow(_ piece: String) {
        let piece = AnswerText.clean(piece)
        answer += answer.isEmpty ? String(piece.drop(while: \.isNewline)) : piece
    }

    /// A whole answer, or the next paragraph of one. What stands there already is not said twice.
    public mutating func add(_ text: String) {
        let text = AnswerText.clean(text).trimmed
        guard !text.isEmpty, !answer.trimmed.hasSuffix(text) else { return }
        breakParagraph()
        answer += text
    }

    /// What comes next does not go on the sentence before.
    public mutating func breakParagraph() {
        guard !answer.isEmpty else { return }
        while !answer.hasSuffix("\n\n") { answer += "\n" }
    }

    public mutating func complete() { isComplete = true }
}

extension String { fileprivate var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) } }

/// Cleans the model's own words. Text from the screen goes through `ScreenText`, which is stricter and stays so.
public enum AnswerText {
    /// Takes out what nobody can see, and what could turn words around. Keeps what Markdown is made of: lines, indents,
    /// quotation marks. Looks at one character at a time, so pieces of a text give the same as all of it.
    public static func clean(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            switch u.value {
            case 0x0A, 0x09, 0x200D, 0xFE0E, 0xFE0F: out.append(u)
            case 0x2028, 0x2029: out.append("\n")
            default:
                switch u.properties.generalCategory {
                case .format, .privateUse, .unassigned, .surrogate, .control: continue
                default: out.append(u)
                }
            }
        }
        return String(out)
    }

    /// "I couldn't find a button …": the task has come to an end, and to say "Done" with a tick over that is wrong. Only the first
    /// sentence counts, because a task that went well may say further down what it left out. In English, like our prompt.
    public static func beginsWithNo(_ s: String) -> Bool {
        let first = clean(s).lowercased().replacing("’", with: "'").replacing("*", with: "").split { ".!?\n:".contains($0) }.first { !$0.allSatisfy(\.isWhitespace) } ?? ""
        return first.trimmingCharacters(in: .whitespaces).contains(#/^(?:(?:sorry|unfortunately|no),? |i'm sorry,? (?:but )?|i looked,? but )*(?:i (?:could ?n't|could not|can't|cannot|can not|was ?n't able|was not able|was unable|am unable|did ?n't find|did not find|do ?n't see|do not see)|there(?:'s| is| was) no |there (?:is|was)n't |nothing was )/#)
    }
}

/// Holds a line that changes often still enough to read: each text stands for a while, and those in between are skipped.
public struct Pacer: Sendable {
    public static let least = Duration.milliseconds(1200)
    public private(set) var shown = ""
    private var since: ContinuousClock.Instant?, waiting: String?
    public init() {}

    /// When to call `advance`. Nil when nothing waits.
    public var next: ContinuousClock.Instant? { waiting == nil ? nil : since.map { $0 + Self.least } }

    public mutating func show(_ text: String, at now: ContinuousClock.Instant = .now) {
        waiting = text == shown ? nil : text
        advance(at: now)
    }
    public mutating func advance(at now: ContinuousClock.Instant = .now) {
        guard let text = waiting, since.map({ now >= $0 + Self.least }) ?? true else { return }
        (shown, since, waiting) = (text, now, nil)
    }
    /// Nothing goes on any more, and that is said at once.
    public mutating func clear() { self = Pacer() }
}
