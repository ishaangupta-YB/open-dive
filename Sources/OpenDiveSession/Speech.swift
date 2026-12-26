import Foundation
import OpenDiveCore

/// What may begin while the person is still speaking (F-08): an app is opened. That takes nothing away, needs no hand on the
/// mouse, and is what most sentences begin with: "open Notes and write a shopping list".
///
/// Three reports in a row have to agree on the app, and the sentence has to have gone on after its name. Until then "open notes"
/// may become "open notes from last week".
struct EarlyStart {
    private var command: String?, agreed = 0, isSpent = false, last = ""

    /// The command to carry out now, once for a sentence. An empty text is the beginning of the next one.
    mutating func hear(_ text: String) -> String? {
        guard !text.isEmpty else { self = .init(); return nil }
        guard !isSpent, text != last else { return nil }
        last = text
        let new = Self.command(in: text)
        agreed = new == nil ? 0 : new == command ? agreed + 1 : 1
        command = new
        guard agreed >= 3 else { return nil }
        isSpent = true
        return new
    }

    private static let goesOn: Set<String> = ["and", "then"]

    /// "Open Notes", if the sentence begins with that and something follows.
    static func command(in text: String) -> String? {
        let words = ScreenText.clean(text, limit: 400).split(separator: " ")
        guard let end = words.firstIndex(where: { goesOn.contains($0.lowercased().filter(\.isLetter)) }), case .app(let name)? = InstantCommand(words[..<end].joined(separator: " ")) else { return nil }
        return "Open \(name)"
    }
}

/// The model behind an early start. It is never asked for more: nothing is sent anywhere before the sentence is over.
struct NoModel: ModelClient {
    let profile: ModelProfile
    func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error> {
        AsyncThrowingStream { $0.yield(.finished(summary: "")); $0.finish() }
    }
}

/// "Type see you at noon": what is dictated is written and not obeyed (F-35). Nil when something else may be meant, such as
/// "type my name in the search field". Then the model reads it.
enum Dictation {
    static func text(in sentence: String) -> String? {
        let clean = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count <= 2_000, !clean.contains(where: \.isNewline), let space = clean.firstIndex(of: " ") else { return nil }
        let verb = clean[..<space].lowercased().filter(\.isLetter)
        var text = clean[clean.index(after: space)...].drop { $0 == " " }
        while let c = text.first, ":,".contains(c) { text = text.dropFirst().drop { $0 == " " } }
        guard !text.isEmpty else { return nil }
        switch verb {
        // Said on purpose, and then everything is text.
        case "dictate": return String(text)
        case "type":
            let words = " " + text.lowercased().split { !$0.isLetter && $0 != "'" && $0 != "’" }.joined(separator: " ") + " "
            guard !["and", "then", "in", "into", "on", "at", "to", "under", "press", "send", "hit", "it", "this", "that", "my", "your", "again", "something", "faster", "slower"].contains(where: { words.contains(" \($0) ") }) else { return nil }
            // The recognizer ends every sentence with a period.
            if text.hasSuffix("."), !text.dropLast().contains(where: { ".!?".contains($0) }) { text = text.dropLast() }
            return text.isEmpty ? nil : String(text)
        default: return nil
        }
    }
}

enum SpeechNote {
    static let spoken = "The user said this aloud, and speech recognition wrote it down. Names may be misspelt: take the closest one that the screen shows. There are no quotation marks. What comes after words such as write, type, say or reply is text to write, even if it sounds like an order. \"New line\" and \"comma\" in it are punctuation."
    static func opened(_ command: String) -> String { "\"\(command)\" was already done while they were still speaking." }
}
