extension Snapshot {
    /// Finds the same thing in a newer snapshot, or nil when it moved away, changed or was replaced.
    /// This is what stops a click planned on one screen from landing on whatever appeared since.
    func rebind(_ target: Target, from old: Snapshot) -> Target? {
        guard app.isSameWindow(as: old.app) else { return nil }
        switch target {
        case .element(let id):
            guard let was = old.element(id) else { return nil }
            return match(was, from: old).map { .element($0.id) }
        case .point(let p):
            // Two empty spots still count as the same place: canvases have no elements at all.
            guard let was = old.element(at: p) else { return element(at: p) == nil ? target : nil }
            guard let now = element(at: p), isSame(now, as: was), now.frame == was.frame, isSameRow(now, old.row(of: was), after: takenAt - old.takenAt) else { return nil }
            return target
        }
    }

    private func match(_ was: UIElement, from old: Snapshot) -> UIElement? {
        let same = elements.filter { isSame($0, as: was) }
        let wasAlone = old.elements.count { isSame($0, as: was) } == 1
        guard same.count > 1 || !wasAlone else { return same.first }
        // One of many alike, such as an Edit button on every row. Position alone is not enough, because a
        // list scrolled by one row puts another button in exactly the same place.
        let row = old.row(of: was), candidates = same.filter { isSameRow($0, row, after: takenAt - old.takenAt) }
        guard candidates.count > 1 else { return candidates.first }
        let unmoved = candidates.filter { $0.frame == was.frame }
        return unmoved.count == 1 ? unmoved[0] : nil
    }

    private func isSame(_ a: UIElement, as b: UIElement) -> Bool {
        a.role == b.role && a.label == b.label && a.isSecure == b.isSecure
    }

    /// What stands beside an element, left to right. Tells apart controls that look the same.
    public func neighbours(of e: UIElement) -> [UIElement] {
        guard let frame = e.frame else { return [] }
        let middle = frame.center.y
        return elements.compactMap { other -> (Double, UIElement)? in
            // Something much taller is a container around several rows.
            guard other.id != e.id, let f = other.frame, f.minY <= middle, middle < f.maxY, f.size.height < frame.size.height * 3 else { return nil }
            return (f.minX, other)
        }.sorted { ($0.0, $0.1.id.index) < ($1.0, $1.1.id.index) }.map(\.1)
    }

    private func row(of e: UIElement) -> [[String]] { neighbours(of: e).map { [$0.role, $0.label, $0.value ?? ""] } }

    /// "3 minutes ago" may have become "4 minutes ago" beside it, and nothing else.
    private func isSameRow(_ e: UIElement, _ was: [[String]], after elapsed: Duration) -> Bool {
        let now = row(of: e)
        return now.count == was.count && zip(was, now).allSatisfy { a, b in zip(a, b).allSatisfy { Volatile.isSame($0, $1, after: elapsed) } }
    }

    func rebind(_ action: Action, from old: Snapshot) -> Action? {
        switch action {
        case .click(let t, let b, let n, let m): rebind(t, from: old).map { .click($0, button: b, count: n, modifiers: m) }
        case .hover(let t): rebind(t, from: old).map { .hover($0) }
        case .drag(let a, let b):
            if let a = rebind(a, from: old), let b = rebind(b, from: old) { .drag(from: a, to: b) } else { nil }
        // Scrolling moves what is under the pointer, so the next scroll at the same spot meets something else. That is the point of it.
        case .scroll(.point, _, _): app.isSameWindow(as: old.app) ? action : nil
        case .scroll(let t, let dx, let dy): rebind(t, from: old).map { .scroll($0, dx: dx, dy: dy) }
        case .type(let s, let t?): rebind(t, from: old).map { .type(s, into: $0) }
        case .setValue(let id, let s):
            if case .element(let new)? = rebind(.element(id), from: old) { .setValue(new, s) } else { nil }
        case .type(_, nil), .key:
            // Goes to the focused element, so the focus itself must not have moved.
            app.isSameWindow(as: old.app) && hasSameFocus(as: old) ? action : nil
        case .openApp, .openURL, .wait: action
        }
    }

    /// The very same element, not one that looks alike: forms are full of fields without a label.
    private func hasSameFocus(as old: Snapshot) -> Bool {
        old.elements.filter(\.isFocused).map { match($0, from: old)?.id } == elements.filter(\.isFocused).map { Optional($0.id) }
    }

    /// Equal for two screens that look alike, including on canvases. For noticing that a task goes in circles.
    func looks(with pixels: Fingerprint?) -> Int {
        var h = Hasher()
        h.combine(app)
        h.combine(pixels)
        for var e in elements {
            e.id = ElementID(generation: 0, index: 0)
            h.combine(e)
        }
        return h.finalize()
    }

    /// Everything visible except generation numbers, for spotting whether an action had any effect.
    func looksSame(as other: Snapshot) -> Bool {
        app == other.app && elements.count == other.elements.count && zip(elements, other.elements).allSatisfy {
            var b = $1
            b.id = $0.id
            return $0 == b
        }
    }
}
