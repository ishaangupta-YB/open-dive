import AppKit

/// Digits only, twelve at most: anything else is refused, as in a card or phone field.
final class DigitMask: Formatter {
    override func string(for obj: Any?) -> String? { obj as? String }
    override func getObjectValue(_ obj: AutoreleasingUnsafeMutablePointer<AnyObject?>?, for string: String,
                                 errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool {
        obj?.pointee = string as NSString
        return true
    }
    override func isPartialStringValid(_ partialString: String, newEditingString newString: AutoreleasingUnsafeMutablePointer<NSString?>?,
                                       errorDescription error: AutoreleasingUnsafeMutablePointer<NSString?>?) -> Bool {
        partialString.count <= 12 && partialString.allSatisfy { ("0"..."9").contains($0) }
    }
}

/// Behaves like the text fields that go wrong in practice. `seen` is what the app itself was told, which
/// is the text that counts: an accessibility value can be set without the app ever hearing of it.
@MainActor final class FieldWatcher: NSObject, NSTextFieldDelegate, NSTextViewDelegate {
    static let words = ["umbrella", "raincoat", "sunflower"]
    var seen: [String: String] = [:]
    private var typed: [String: String] = [:]

    func reset() { seen = [:]; typed = [:] }

    func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSTextField, let editor = field.currentEditor() as? NSTextView,
              let name = field.accessibilityLabel() else { return }
        let text = field.stringValue
        switch name {
        case "Slow": usleep(20_000)
        case "Formatting": // 123-456-789, caret at the end
            let digits = text.filter(\.isNumber)
            let grouped = stride(from: 0, to: digits.count, by: 3).map { String(digits.dropFirst($0).prefix(3)) }.joined(separator: "-")
            field.stringValue = grouped
            editor.setSelectedRange(NSRange(location: grouped.utf16.count, length: 0))
        case "Completing": // offers the rest of a known word as selected text
            let grew = text.count > (typed[name] ?? "").count
            typed[name] = text
            let last = text.split(separator: " ", omittingEmptySubsequences: false).last.map(String.init) ?? ""
            guard grew, last.count > 1, let word = Self.words.first(where: { $0.hasPrefix(last) && $0 != last }) else { break }
            field.stringValue = text + word.dropFirst(last.count)
            editor.setSelectedRange(NSRange(location: text.utf16.count, length: word.utf16.count - last.utf16.count))
        default: break
        }
        seen[name] = field.stringValue
        record("text", name, field.stringValue.count)
    }

    func textDidChange(_ notification: Notification) {
        guard let view = notification.object as? NSTextView, let name = view.accessibilityLabel() else { return }
        seen[name] = view.string
        record("text", name, view.string.count)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        record("command", control.accessibilityLabel() ?? "", NSStringFromSelector(commandSelector))
        return false
    }
}

@MainActor func fieldsScene(_ arguments: [String]) {
    recordEvents()
    let watcher = FieldWatcher()
    retained.append(watcher)
    var fields: [String: NSView] = [:], views: [NSView] = []
    for name in ["Plain", "Slow", "Masked", "Formatting", "Completing", "Secret"] {
        let field = name == "Secret" ? NSSecureTextField() : NSTextField()
        if name == "Masked" { field.formatter = DigitMask() }
        field.setAccessibilityLabel(name)
        field.delegate = watcher
        field.widthAnchor.constraint(equalToConstant: 440).isActive = true
        fields[name] = field
        views.append(field)
    }
    let scroller = NSTextView.scrollableTextView(), text = scroller.documentView as! NSTextView
    text.setAccessibilityLabel("Correcting")
    text.delegate = watcher
    text.isRichText = false
    text.isContinuousSpellCheckingEnabled = true
    text.isAutomaticSpellingCorrectionEnabled = true
    text.isAutomaticQuoteSubstitutionEnabled = true
    text.isAutomaticDashSubstitutionEnabled = true
    text.isAutomaticTextReplacementEnabled = true
    fields["Correcting"] = text
    scroller.translatesAutoresizingMaskIntoConstraints = false
    scroller.widthAnchor.constraint(equalToConstant: 440).isActive = true
    scroller.heightAnchor.constraint(equalToConstant: 120).isActive = true
    views.append(scroller)

    let main = window("Fields", views)
    obey(arguments.first) { words in
        let name = words.count > 1 ? words[1] : ""
        switch words[0] {
        case "clear": // leaves the named field focused
            main.makeFirstResponder(nil)
            for case let field as NSTextField in fields.values { field.stringValue = "" }
            text.string = ""
            watcher.reset()
            NSApp.activate(ignoringOtherApps: true)
            main.makeKeyAndOrderFront(nil)
            main.makeFirstResponder(fields[name])
        case "focus": main.makeFirstResponder(fields[name])
        case "value":
            let shown = (fields[name] as? NSTextField)?.stringValue ?? text.string
            record("value", name, quoted(shown) + "|", quoted(watcher.seen[name] ?? "") + "|")
        default: break
        }
    }
}
