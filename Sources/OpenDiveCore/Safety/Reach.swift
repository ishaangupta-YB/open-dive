/// What a click or a key can activate. Clicks and keys go through the same `Assessor.activating`, so a key
/// is judged as the strictest click it could stand for.
struct Reach {
    var elements: [UIElement] = []
    /// Buttons too far from the field to be its own. They could still be it, so they count for something.
    var far: [UIElement] = []
    /// Nobody knows what has the focus, so anything on the screen may receive the key.
    var isUnknown = false
}

extension Scene {
    /// What takes the keys. A page or a window with the focus only says that it is somewhere inside.
    var receivers: [UIElement] {
        snapshot.elements.filter { e in
            guard e.isFocused else { return false }
            switch e.role {
            case "WebArea", "Window", "Application", "ScrollArea", "SplitGroup": return false
            case "Group": return !e.label.isEmpty
            default: return true
            }
        }
    }

    /// The field that takes text, or else whatever takes the keys.
    var focused: UIElement? {
        let all = receivers
        return all.first(where: Self.isInput) ?? all.first
    }

    static func isSearch(_ e: UIElement) -> Bool {
        isInput(e) && (e.role == "SearchField" || e.subrole.hasSuffix("SearchField") || senses(e.label).contains(.search))
    }

    /// The space bar presses the focused control, Return that or the button of the form around it.
    /// `field` is where text was just typed, if that is known better than the focus.
    func reach(of key: Key, from field: UIElement? = nil, withCommand: Bool = false) -> Reach {
        // An open menu takes the keys first. A page can only draw something that looks like one.
        let highlighted = snapshot.elements.filter { $0.isSelected && $0.role == "MenuItem" }
        if !highlighted.isEmpty, !highlighted.contains(where: isInPage) { return Reach(elements: highlighted) }

        var focus = field.map { [$0] } ?? receivers
        if focus.isEmpty, !isBrowser { focus = selection.filter(\.isSelected) }
        guard let first = focus.first else { return Reach(elements: snapshot.elements.filter(Self.isControl), isUnknown: true) }
        var out = Reach(elements: focus.filter { !Self.isInput($0) } + highlighted)
        guard key == .enter else { return out }

        let input = focus.first(where: Self.isInput), box = dialog(around: input ?? first)
        if let input, input.role == "TextArea", !withCommand, !isBrowser, !isChat { return out } // a line break
        if input == nil, box == nil, isBrowser ? isInPage(first) : !Self.isControl(first) { return out }

        let buttons = (box.map(contents) ?? snapshot.elements).filter { $0.role == "Button" }
        let known = buttons.filter(\.isDefault)
        if !known.isEmpty { out.elements += known; return out }
        if let input, Self.isSearch(input) { return out }
        // Outside a dialog Return only ends the editing of a name or a cell here.
        if box == nil, !apps.isDisjoint(with: [.finder, .documents]) { return out }
        // Every icon without a name would ask, so only the one that follows the field counts.
        let next = input.flatMap { i in buttons.first { $0.id.index > i.id.index } }
        for button in buttons where button.id == next?.id || !button.label.isEmpty {
            let isNear = (input ?? first).frame.flatMap { f in button.frame.map { abs($0.center.y - f.center.y) <= 300 } } ?? true
            if isNear || button.id == next?.id { out.elements.append(button) } else { out.far.append(button) }
        }
        return out
    }
}
