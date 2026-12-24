/// What a key can activate. Clicks and keys go through the same `Assessor.activating`, so a key is judged as
/// the strictest click it could stand for.
struct Reach {
    var elements: [UIElement]
    /// Nobody knows what has the focus, so anything on the screen may receive the key.
    var isUnknown = false
}

extension Scene {
    /// What takes the keys. A page or a window with the focus only says that it is somewhere inside.
    var receivers: [UIElement] {
        snapshot.elements.filter { e in
            guard e.isFocused else { return false }
            switch e.role {
            case "WebArea", "Window", "Application", "ScrollArea", "SplitGroup", "Sheet", "Dialog", "Popover", "Drawer": return false
            case "Group": return !e.label.isEmpty
            default: return !Self.isDialog(e)
            }
        }
    }

    /// The field that takes text, or else whatever takes the keys.
    var focused: UIElement? {
        let all = receivers
        return all.first(where: Self.isInput) ?? all.first
    }

    static func isSearch(_ e: UIElement) -> Bool { isInput(e) && (hasSearchRole(e) || senses(e.label).contains(.search)) }
    static func hasSearchRole(_ e: UIElement) -> Bool { e.role == "SearchField" || e.subrole.hasSuffix("SearchField") }

    /// The space bar presses what has the focus. Return presses that, and every default, dialog and form button on
    /// show may take it too: a selected row is no focus, and what a field or a button is called removes nothing.
    /// `field` is where text was just typed, if that is known better than the focus.
    func reach(of key: Key, from field: UIElement? = nil, withCommand: Bool = false) -> Reach {
        let focus = field.map { [$0] } ?? receivers
        guard !focus.isEmpty else { return Reach(elements: snapshot.elements.filter(Self.isControl), isUnknown: true) }
        let pressed = focus.filter { !Self.isInput($0) } + snapshot.elements.filter { $0.isSelected && $0.role == "MenuItem" }
        guard key == .enter else { return Reach(elements: pressed) }

        // A page may call its order button a box, but a page full of links is no form.
        let buttons = snapshot.elements.filter { $0.role == "Button" || Self.isControl($0) && $0.role != "Link" && isInPage($0) }
        // Every icon without a name would ask, so of those only the one that follows the field counts.
        let next = focus.first(where: Self.isInput).flatMap { i in buttons.first { $0.id.index > i.id.index } }
        let isForm = !endsAnEdit(focus, withCommand)
        return Reach(elements: pressed + buttons.filter { b in b.isDefault || dialog(around: b) != nil || isForm && (b.id == next?.id || !Self.isBlank(b.label)) })
    }

    /// In a native window outside a dialog only the default button answers to Return. That holds where the system
    /// names it, in text, in lists and in fields that belong to the system or to an app known to work that way.
    private func endsAnEdit(_ focus: [UIElement], _ withCommand: Bool) -> Bool {
        guard !isBrowser, isMail || !snapshot.elements.contains(where: { $0.role == "WebArea" }) else { return false }
        if snapshot.elements.contains(where: \.isDefault) || !apps.isDisjoint(with: [.finder, .documents]) { return true }
        return focus.allSatisfy { e in
            if e.role == "TextArea" { return !withCommand && !isChat }
            return Self.isInput(e) ? Self.hasSearchRole(e) : !Self.isControl(e)
        }
    }
}
