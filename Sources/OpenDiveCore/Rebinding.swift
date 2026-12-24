extension Snapshot {
    /// Finds the same thing in a newer snapshot, or nil when it moved away, changed or was replaced.
    /// This is what stops a click planned on one screen from landing on whatever appeared since.
    func rebind(_ target: Target, from old: Snapshot) -> Target? {
        guard app.isSameWindow(as: old.app) else { return nil }
        switch target {
        case .element(let id):
            guard let was = old.element(id) else { return nil }
            return match(was).map { .element($0.id) }
        case .point(let p):
            let was = old.element(at: p), now = element(at: p)
            // Two empty spots still count as the same place: canvases have no elements at all.
            guard was?.role == now?.role, was?.label == now?.label else { return nil }
            return target
        }
    }

    private func match(_ was: UIElement) -> UIElement? {
        let same = elements.filter { $0.role == was.role && $0.label == was.label && $0.isSecure == was.isSecure }
        guard same.count > 1 else { return same.first }
        // Identical rows in a list: only an unmoved one is certain to be the one that was meant.
        let unmoved = same.filter { $0.frame == was.frame }
        return unmoved.count == 1 ? unmoved[0] : nil
    }

    func rebind(_ action: Action, from old: Snapshot) -> Action? {
        switch action {
        case .click(let t, let b, let n, let m): rebind(t, from: old).map { .click($0, button: b, count: n, modifiers: m) }
        case .hover(let t): rebind(t, from: old).map { .hover($0) }
        case .drag(let a, let b):
            if let a = rebind(a, from: old), let b = rebind(b, from: old) { .drag(from: a, to: b) } else { nil }
        case .scroll(let t, let dx, let dy): rebind(t, from: old).map { .scroll($0, dx: dx, dy: dy) }
        case .type(let s, let t?): rebind(t, from: old).map { .type(s, into: $0) }
        case .setValue(let id, let s):
            if case .element(let new)? = rebind(.element(id), from: old) { .setValue(new, s) } else { nil }
        case .type(_, nil), .key:
            // Goes to the focused element, so the focus itself must not have moved.
            app.isSameWindow(as: old.app) && focusKey == old.focusKey ? action : nil
        case .openApp, .openURL, .wait: action
        }
    }

    private var focusKey: [String] { elements.filter(\.isFocused).flatMap { [$0.role, $0.label] } }

    /// Everything visible except generation numbers, for spotting whether an action had any effect.
    func looksSame(as other: Snapshot) -> Bool {
        app == other.app && elements.count == other.elements.count && zip(elements, other.elements).allSatisfy {
            var b = $1
            b.id = $0.id
            return $0 == b
        }
    }
}
