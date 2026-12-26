/// What an element says about itself at one moment.
public struct Look: Sendable, Hashable {
    public var role: String, label: String
    /// Nil when it was not asked for, which proves nothing either way.
    public var value: String?
    public var frame: Rect<ScreenSpace>?
    public var isEnabled: Bool, isSecure: Bool

    public init(role: String, label: String, value: String? = nil, frame: Rect<ScreenSpace>? = nil, isEnabled: Bool = true, isSecure: Bool = false) {
        self.role = role
        self.label = label
        self.value = value
        self.frame = frame
        self.isEnabled = isEnabled
        self.isSecure = isSecure
    }

    public init(_ e: UIElement) {
        self.init(role: e.role, label: e.label, value: e.value ?? "", frame: e.frame, isEnabled: e.isEnabled, isSecure: e.isSecure)
    }

    /// The unnamed triangle before a folder in a list. Finder calls it a group while something is dragged over the row, and it
    /// says nothing about whose row it is.
    var isFold: Bool { label.isEmpty && (value ?? "").isEmpty && !isSecure && (role == "DisclosureTriangle" || role == "Group") }

    func isLike(_ other: Look) -> Bool { role == other.role && label == other.label && isSecure == other.isSecure }
}

/// The one answer to "is this still the control the decision was about?".
///
/// It is written down when the decision is made, as facts that must still hold. The runner asks it of a newer
/// snapshot, and every driver of the live screen right before each event. They differ only in how they look.
public struct Proof: Sendable, Hashable {
    public struct Fact: Sendable, Hashable {
        public var id: ElementID
        public var look: Look
    }

    /// The control itself first, then what stands beside it, if that is needed to tell it from others.
    public var facts: [Fact]
    var takenAt: ContinuousClock.Instant

    public var target: Fact { facts[0] }

    /// For a control that no snapshot has seen, such as the field that Tab moved on to.
    public init(of look: Look) {
        facts = [Fact(id: ElementID(generation: 0, index: 0), look: look)]
        takenAt = .now
    }

    fileprivate init(_ facts: [Fact], _ takenAt: ContinuousClock.Instant) { (self.facts, self.takenAt) = (facts, takenAt) }

    public enum Failure: Sendable, Hashable, CustomStringConvertible {
        case gone, replaced(String), secure, otherRow, moved, disabled
        public var description: String {
            switch self {
            case .gone: "it is gone"
            case .replaced(let role): "it is now another \(role)"
            case .secure: "it is now a password field"
            case .otherRow: "the same control now belongs to something else"
            case .moved: "it moved"
            case .disabled: "it is disabled"
            }
        }
    }

    /// Nil while every fact holds. `inPlace` when a coordinate from the snapshot is about to be used: an element may
    /// move, a coordinate may not.
    public func failure(inPlace: Bool = false, at now: ContinuousClock.Instant = .now, looking look: (ElementID) -> Look?) -> Failure? {
        let was = target.look
        guard let seen = look(target.id) else { return .gone }
        guard seen.isSecure == was.isSecure else { return seen.isSecure ? .secure : .replaced(seen.role) }
        guard seen.isLike(was) else { return .replaced(seen.role) }
        if inPlace {
            guard let a = seen.frame, let b = was.frame, a.isClose(to: b) else { return .moved }
        }
        for fact in facts.dropFirst() {
            guard let there = look(fact.id), there.role == fact.look.role || fact.look.isFold && there.isFold else { return .otherRow }
            // "3 minutes ago" may have become "4 minutes ago" beside it, and nothing else.
            for (a, b) in [(fact.look.label, there.label), (fact.look.value ?? "", there.value ?? fact.look.value ?? "")] where !Volatile.isSame(a, b, after: now - takenAt) {
                return .otherRow
            }
        }
        // Last, because it is still the same control then.
        return seen.isEnabled ? nil : .disabled
    }

    /// Every look at another app takes time in which things may change, so right before an event the first of a long
    /// row have to do. The runner has compared all of it a moment before.
    public var brief: Proof { Proof(Array(facts.prefix(9)), takenAt) }
}

extension Snapshot {
    /// `byPoint` when the target was named by a coordinate and `e` is only what happened to be there.
    public func proof(of e: UIElement, byPoint: Bool = false) -> Proof {
        let look = Look(e)
        let isOneOfMany = elements.contains { $0.id != e.id && look.isLike(Look($0)) }
        return proof(of: e, withRow: byPoint || isOneOfMany)
    }

    private func proof(of e: UIElement, withRow: Bool) -> Proof {
        Proof(([e] + (withRow ? neighbours(of: e) : [])).map { Proof.Fact(id: $0.id, look: Look($0)) }, takenAt)
    }

    /// Whether `e`, in this snapshot, is what `proof` was written about, row included. Nothing here has the handle
    /// it had then, so what stood beside it is compared from left to right, and nothing may have joined it.
    private func isSame(_ e: UIElement, as proof: Proof, inPlace: Bool = false) -> Bool {
        let row = neighbours(of: e)
        guard row.count == proof.facts.count - 1 else { return false }
        let now = Dictionary(uniqueKeysWithValues: zip(proof.facts.map(\.id), [e] + row).map { ($0, Look($1)) })
        let failure = proof.failure(inPlace: inPlace, at: takenAt) { now[$0] }
        return failure == nil || failure == .disabled // the runner says so itself
    }

    /// Finds the same thing in a newer snapshot, or nil when it moved away, changed or was replaced.
    /// This is what stops a click planned on one screen from landing on whatever appeared since.
    func rebind(_ target: Target, from old: Snapshot) -> Target? {
        guard app.isSameWindow(as: old.app) else { return nil }
        switch target {
        case .element(let id): return old.element(id).flatMap { match($0, from: old) }.map { .element($0.id) }
        case .point(let p):
            // Two empty spots still count as the same place: canvases have no elements at all.
            guard let was = old.element(at: p) else { return element(at: p) == nil ? target : nil }
            guard let now = element(at: p), isSame(now, as: old.proof(of: was, byPoint: true), inPlace: true) else { return nil }
            return target
        }
    }

    private func match(_ was: UIElement, from old: Snapshot) -> UIElement? {
        let look = Look(was), same = elements.filter { look.isLike(Look($0)) }
        let wasAlone = !old.elements.contains { $0.id != was.id && look.isLike(Look($0)) }
        guard same.count > 1 || !wasAlone else { return same.first }
        // One of many alike, such as an Edit button on every row. Position alone is not enough, because a
        // list scrolled by one row puts another button in exactly the same place.
        let proof = old.proof(of: was, withRow: true), candidates = same.filter { isSame($0, as: proof) }
        guard candidates.count > 1 else { return candidates.first }
        let unmoved = candidates.filter { $0.frame == was.frame }
        return unmoved.count == 1 ? unmoved[0] : nil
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
            app.isSameWindow(as: old.app) && hasSameFocus(as: old) && !hasNewDialog(since: old) ? action : nil
        case .openApp, .openURL, .wait: action
        }
    }

    /// The same across a step of our own, from the screen just before it to the one just after. Return and Tab move the
    /// focus, and whoever planned "type, tab, type" meant exactly that. But not into a dialog, window or page that came
    /// with it: nobody has looked at that yet.
    func rebind(_ action: Action, acrossOwnStepFrom old: Snapshot) -> Action? {
        guard action.goesToFocus else { return rebind(action, from: old) }
        return app.isSameWindow(as: old.app) && app.url == old.app.url && !hasNewDialog(since: old, reading: true) ? action : nil
    }

    /// Sheets seldom have a name, so it also counts them. `reading` compares what they say too: right after a step of
    /// ours another one may stand in the place of the first. Not at other times, or nobody could cancel a sheet that
    /// counts its files.
    private func hasNewDialog(since old: Snapshot, reading: Bool = false) -> Bool {
        var known = old.dialogs(reading)
        return dialogs(reading).contains { new in
            guard let i = known.firstIndex(where: { $0.look.isLike(new.look) && Volatile.isSame($0.words, new.words, after: takenAt - old.takenAt) }) else { return true }
            known.remove(at: i)
            return false
        }
    }

    private func dialogs(_ reading: Bool) -> [(look: Look, words: String)] {
        let found = elements.filter(Scene.isDialog)
        guard reading, !found.isEmpty else { return found.map { (Look($0), "") } }
        let scene = Scene(self, TaskContext())
        return found.map { d in (Look(d), scene.contents(of: d).filter { $0.role == "StaticText" || $0.role == "Heading" }.map { $0.label.isEmpty ? $0.value ?? "" : $0.label }.joined(separator: "\n")) }
    }

    /// The very same element, not one that looks alike: forms are full of fields without a label.
    private func hasSameFocus(as old: Snapshot) -> Bool {
        old.elements.filter(\.isFocused).map { match($0, from: old)?.id } == elements.filter(\.isFocused).map { Optional($0.id) }
    }
}

extension Action {
    /// Has no target of its own: it reaches whatever has the focus.
    var goesToFocus: Bool {
        switch self {
        case .key, .type(_, nil): true
        default: false
        }
    }
}
