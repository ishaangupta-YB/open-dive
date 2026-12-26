import Foundation
import OpenDiveCore

/// A sentence that is one simple command and nothing else. Anything more, and anything doubtful, is for the model:
/// "open notes" is one, "open notes and write a list" is not.
enum InstantCommand: Sendable, Hashable {
    case app(String), site(URL)
    /// Part of the visible height, downwards.
    case scroll(Double), scrollToEnd(down: Bool)
    case closeWindow, closeTab, undo
    /// Exactly this, where the caret is.
    case write(String)

    init?(_ sentence: String) {
        if let text = Dictation.text(in: sentence) { self = .write(text); return }
        guard let words = Self.words(of: sentence) else { return nil }
        let text = words.joined(separator: " ").lowercased()
        if let found = Self.fixed(text) { self = found; return }
        guard let verb = Self.opening.first(where: { text.hasPrefix($0 + " ") }) else { return nil }
        var rest = Array(words.dropFirst(verb.split(separator: " ").count))
        if rest.count > 1, ["the", "my"].contains(rest[0].lowercased()) { rest.removeFirst() }
        if rest.count == 1, let url = Self.address(rest[0]) { self = .site(url); return }
        if rest.count > 1, ["app", "application"].contains(rest.last!.lowercased()) { rest.removeLast() }
        guard (1...4).contains(rest.count), rest.allSatisfy(Self.mayBeName) else { return nil }
        let name = rest.joined(separator: " ")
        self = .app(name == name.lowercased() ? rest.map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ") : name)
    }

    /// What steers the session itself, also while a task runs.
    enum Control: Sendable, Hashable { case stop, pause, resume }
    static func control(_ sentence: String) -> Control? {
        switch words(of: sentence)?.joined(separator: " ").lowercased() {
        case "stop", "stop it", "stop that", "stop now", "cancel", "cancel that", "abort": .stop
        case "pause", "wait", "hold on", "hold on a second", "wait a second", "wait a moment": .pause
        case "resume", "continue", "go on", "carry on", "keep going": .resume
        default: nil
        }
    }

    // MARK: Grammar

    private static let opening = ["open up", "open", "launch", "start", "switch over to", "switch to", "go to", "bring up"]
    private static let politeness = [["please"], ["can", "you"], ["could", "you"], ["ok"], ["okay"], ["now"]]

    /// Without politeness and the mark at the end. Nil for more than a short sentence.
    private static func words(of sentence: String) -> [String]? {
        guard sentence.count <= 80, !sentence.contains(where: \.isNewline) else { return nil }
        var text = ScreenText.clean(sentence)
        while let last = text.last, ".!?…".contains(last) { text.removeLast() }
        var words = text.split { $0 == " " || $0 == "," }.map(String.init)
        while let polite = politeness.first(where: { words.count > $0.count && words.prefix($0.count).map { $0.lowercased() } == $0 }) { words.removeFirst(polite.count) }
        while words.count > 1, ["please", "now"].contains(words.last!.lowercased()) { words.removeLast() }
        return words.isEmpty ? nil : words
    }

    private static func fixed(_ text: String) -> Self? {
        switch text {
        case "undo", "undo that", "undo this", "undo it", "undo the last change", "undo last change", "undo the last step", "undo the last thing": .undo
        case "close window", "close the window", "close this window", "close the current window": .closeWindow
        case "close tab", "close the tab", "close this tab", "close the current tab": .closeTab
        case "scroll down", "scroll down more", "scroll further down", "scroll down further", "scroll down a page", "scroll down one page", "scroll down again", "page down": .scroll(0.8)
        case "scroll up", "scroll up more", "scroll further up", "scroll up further", "scroll up a page", "scroll up one page", "scroll up again", "scroll back up", "page up": .scroll(-0.8)
        case "scroll down a bit", "scroll down a little", "scroll down a little bit": .scroll(0.3)
        case "scroll up a bit", "scroll up a little", "scroll up a little bit": .scroll(-0.3)
        case "scroll to top", "scroll to the top", "scroll all the way up", "go to the top", "scroll to the top of the page", "back to the top", "back to top": .scrollToEnd(down: false)
        case "scroll to bottom", "scroll to the bottom", "scroll all the way down", "go to the bottom", "scroll to the bottom of the page", "scroll to the end": .scrollToEnd(down: true)
        default: nil
        }
    }

    /// Words that make a name into something else: a thing inside an app, or the beginning of a longer request.
    private static let notInNames: Set<String> = [
        "a", "an", "and", "then", "in", "on", "at", "from", "with", "to", "for", "of", "about", "as", "or", "new", "all", "every", "this", "that", "these", "those", "it", "them", "my", "your", "the",
        "first", "second", "third", "last", "next", "previous", "file", "files", "folder", "document", "window", "tab", "page", "website", "site", "link", "menu", "email", "attachment",
    ]
    private static func mayBeName(_ word: String) -> Bool {
        // "report.pdf" is a file, "Notes.app" an app.
        guard !word.dropFirst().contains(".") || word.lowercased().hasSuffix(".app") else { return false }
        return !notInNames.contains(word.lowercased()) && word.contains { $0.isLetter || $0.isNumber } && word.allSatisfy { $0.isLetter || $0.isNumber || ".&+-'’".contains($0) }
    }

    /// Only with an ending that is no kind of file: "open report.md" means a file, although .md is a country.
    private static let endings: Set<String> = ["com", "org", "net", "edu", "gov", "io", "dev", "ai", "app", "info", "co", "me", "tv", "de", "uk", "fr", "es", "it", "nl", "be", "ch", "at", "se", "no", "dk", "fi", "eu", "us", "ca", "au", "nz", "in", "jp", "br", "mx", "ie", "pt", "cz"]
    private static func address(_ word: String) -> URL? {
        let hasScheme = ["https://", "http://"].contains { word.lowercased().hasPrefix($0) }
        guard let url = URL(string: hasScheme ? word : "https://" + word), let host = url.host?.lowercased(), url.user == nil, url.port == nil else { return nil }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") } }) else { return nil }
        // "Notes.app" is a program.
        guard endings.contains(String(parts.last!)), hasScheme || parts.last! != "app" || parts.count > 2 || url.path.count > 1 else { return nil }
        return url
    }
}

/// Decides the first turn itself when the person gave an instant command, and leaves everything else to the model
/// behind it. It is a model like any other to the runner, so its steps pass the same gate and are checked the same way.
/// Like every model it remembers nothing: what it did is in the history.
struct InstantModel: ModelClient {
    let command: InstantCommand
    let model: any ModelClient
    var profile: ModelProfile { model.profile }

    func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error> {
        guard let events = decide(history) else { return model.next(Self.withoutGlance(history)) }
        return AsyncThrowingStream { out in
            for event in events { out.yield(event) }
            out.finish()
        }
    }

    /// Nil when it is the model's turn.
    private func decide(_ history: [HistoryItem]) -> [ModelEvent]? {
        var screens: [Snapshot] = [], results: [StepOutcome] = [], requests = 0
        for item in history {
            switch item {
            case .user: requests += 1
            case .observation(let s): screens.append(s)
            case .result(_, let outcome): results.append(outcome)
            default: break
            }
        }
        guard requests == 1, let screen = screens.last else { return nil } // a correction may mean anything
        // One step for every look so far, all of which worked.
        guard results.count == screens.count - 1, results.allSatisfy({ $0 == .verified }) else { return nil }
        return results.isEmpty ? start(on: screen) : goOn(from: screens[screens.count - 2], to: screen, steps: results.count)
    }

    private func start(on screen: Snapshot) -> [ModelEvent] {
        let look = [ModelEvent.look] // not certain: the next turn has a picture, and is the model's
        switch command {
        case .app(let name): return [.action(.openApp(name)), .finished(summary: "\(name) is open.")]
        case .site(let url): return [.action(.openURL(url)), .finished(summary: "Opening \(url.host ?? "the page").")]
        case .scroll(let part):
            guard let area = Self.scrollArea(of: screen) else { return look }
            return [.action(.scroll(.element(area.id), dx: 0, dy: (area.height * part).rounded())), .finished(summary: "Scrolled \(part > 0 ? "down" : "up").")]
        case .scrollToEnd(let down):
            guard let area = Self.scrollArea(of: screen) else { return look }
            return [.action(.scroll(.element(area.id), dx: 0, dy: down ? 20_000 : -20_000))]
        case .closeTab:
            guard screen.app.url != nil else { return look }
            return [.action(.key(.character("w"), modifiers: .command))]
        case .closeWindow:
            let buttons = screen.elements.filter { $0.subrole == "CloseButton" }
            if buttons.count == 1 { return [.action(.click(.element(buttons[0].id)))] }
            // In a browser the shortcut closes one tab of many.
            guard buttons.isEmpty, screen.app.url == nil else { return look }
            return [.action(.key(.character("w"), modifiers: .command))]
        case .write(let text):
            let fields: Set = ["TextField", "TextArea", "SearchField", "ComboBox"]
            guard screen.elements.contains(where: { $0.isFocused && !$0.isSecure && fields.contains($0.role) }) else { return look }
            return [.action(.type(text)), .finished(summary: "Written.")]
        case .undo: return [.action(.key(.character("z"), modifiers: .command)), .finished(summary: "Took back the last change.")]
        }
    }

    /// Whether what changed on the screen is what was asked for. A window with unsaved work asks instead of closing.
    private func goOn(from old: Snapshot, to new: Snapshot, steps: Int) -> [ModelEvent]? {
        switch command {
        case .closeTab, .closeWindow:
            guard !new.app.isSameWindow(as: old.app), !new.elements.contains(where: { $0.role == "Sheet" || $0.subrole.hasSuffix("Dialog") }) else { return nil }
            return [.finished(summary: command == .closeTab ? "Closed the tab." : "Closed the window.")]
        case .scrollToEnd(let down):
            guard !(down ? new.moreBelow : new.moreAbove).isEmpty else { return [.finished(summary: "This is the \(down ? "bottom" : "top").")] }
            guard steps < 5 else { return nil }
            return start(on: new)
        default: return nil
        }
    }

    /// The one large thing that scrolls. Nil when there is none, or another beside it that may be meant as well.
    private static func scrollArea(of screen: Snapshot) -> (id: ElementID, height: Double)? {
        let roles: Set = ["WebArea", "ScrollArea", "Table", "List", "Outline", "TextArea", "Browser", "Collection"]
        let areas = screen.elements.compactMap { e in e.frame.flatMap { roles.contains(e.role) && !$0.size.isEmpty ? (e.id, $0, $0.size.width * $0.size.height) : nil } }
        guard let largest = areas.max(by: { $0.2 < $1.2 }) else { return nil }
        let isAlone = areas.allSatisfy { area in area.2 < largest.2 / 2 || area.1.intersection(largest.1) != nil }
        return isAlone ? (largest.0, largest.1.size.height) : nil
    }

    /// A first look without a picture, after which nothing was done, says nothing to the model.
    private static func withoutGlance(_ history: [HistoryItem]) -> [HistoryItem] {
        let looks = history.indices.filter { if case .observation = history[$0] { true } else { false } }
        guard looks.count > 1, !history[looks[0]..<looks[1]].contains(where: { if case .result = $0 { true } else { false } }) else { return history }
        var history = history
        history.remove(at: looks[0])
        return history
    }
}
