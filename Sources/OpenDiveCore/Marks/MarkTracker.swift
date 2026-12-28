import Foundation

/// Turns what a model wants drawn into what is on the screen now. It is told about drawings, newer snapshots and
/// the time, and `marks` is always what the overlay should show.
///
/// A mark belongs to a control. It moves with it, is hidden while the control cannot be seen or another window is
/// in front, and is forgotten if that lasts. `Snapshot.rebind` decides whether it is still the same control.
public struct MarkTracker: Sendable {
    /// How long a mark waits for its target to come back into view.
    static let patience = Duration.seconds(30)
    /// For shapes on a control. Nobody follows a hint for longer, and looking for its target costs something.
    static let life = Duration.seconds(300)
    /// For shapes on a spot, where nobody can tell whether the picture below has changed.
    static let shortLife = Duration.seconds(20)
    static let most = 24, mostPoints = 500

    private struct Item: Sendable {
        var mark: Mark, until: ContinuousClock.Instant
        var anchor: Anchor?
        var missingSince: ContinuousClock.Instant?
        /// Drawing it again replaces it, so that a score can change and nothing piles up.
        func isReplaced(by new: Item) -> Bool {
            guard mark.shape == new.mark.shape else { return false }
            if mark.shape == .step { return mark.number == new.mark.number }
            return mark.shape != .line && anchor?.target == new.anchor?.target && anchor?.part == new.anchor?.part && anchor?.screen.generation == new.anchor?.screen.generation
        }
    }

    /// What a mark hangs on, as it was when it was last seen.
    private struct Anchor: Sendable {
        var target: Target, screen: Snapshot
        /// The marked part of the control, measured from its corner. Nil when it is all of it.
        var part: Rect<ScreenSpace>?

        func frame(in screen: Snapshot) -> Rect<ScreenSpace>? {
            guard case .element(let id) = target else { return part }
            guard let whole = screen.element(id)?.frame, !whole.size.isEmpty else { return nil }
            guard let part else { return whole }
            let now = part.moved(x: whole.minX, y: whole.minY)
            return whole.contains(now.center) ? now : nil // the window has become smaller
        }
    }

    private var items: [Item] = []
    private var latest: Snapshot?
    public private(set) var color: Mark.Color?
    private var lastID = 0

    public init() {}

    /// What to show now, in the order it was drawn.
    public var marks: [Mark] { items.filter { $0.missingSince == nil }.map(\.mark) }
    /// Whether somebody has to look at the screen now and then for the marks to stay right.
    public var needsLooks: Bool { items.contains { $0.anchor != nil } }
    /// When to call `expire` next. Nil when nothing will.
    public var nextExpiry: ContinuousClock.Instant? { items.map(ends).min() }

    /// `screen` is the snapshot the target belongs to, newest or not. False when there is nothing to point at, which
    /// the model has to be told.
    @discardableResult
    public mutating func draw(_ drawing: Drawing, on screen: Snapshot, at now: ContinuousClock.Instant = .now) -> Bool {
        look(screen, at: now)
        switch drawing {
        case .erase: items = []
        case .color(let new):
            color = new
            for i in items.indices { items[i].mark.color = new }
        case .line(let points):
            let points = points.filter { $0.x.isFinite && $0.y.isFinite }.prefix(Self.mostPoints)
            guard points.count > 1, let first = points.first else { return false }
            let frame = points.dropFirst().reduce(Rect(x: first.x, y: first.y, width: 0, height: 0)) { $0.including($1) }
            // A loop around a button belongs to the button.
            add(Mark(id: 0, shape: .line, frame: frame, points: Array(points)), Self.anchor(frame.center, frame, isWhole: false, on: screen), now + Self.shortLife, now)
        case .mark(let shape, let target, let text, let number):
            var mark = Mark(id: 0, shape: shape, text: ScreenText.clean(text, limit: shape == .bubble ? 400 : shape == .badge ? 60 : 120))
            guard shape != .line, !mark.text.isEmpty || (shape != .bubble && shape != .badge) else { return false }
            if shape == .step { mark.number = min(max(number ?? (items.compactMap(\.mark.number).max() ?? 0) + 1, 0), 99) }
            var anchor: Anchor?, life = Self.life
            switch target {
            case nil: guard shape == .bubble || shape == .badge else { return false }
            case .element: anchor = Anchor(target: target!, screen: screen)
            case .point(let p):
                guard p.x.isFinite, p.y.isFinite else { return false }
                anchor = Self.anchor(p, Rect(x: p.x - 20, y: p.y - 20, width: 40, height: 40), isWhole: true, on: screen)
                if anchor?.part != nil { life = Self.shortLife }
            }
            if let anchor {
                mark.frame = anchor.frame(in: screen)
                guard mark.frame != nil else { return false }
            }
            add(mark, anchor, now + (shape == .bubble ? Self.readingTime(mark.text) : life), now)
        }
        return true
    }

    /// Moves everything to where it is on a newer screen. An older one is ignored.
    public mutating func look(_ screen: Snapshot, at now: ContinuousClock.Instant = .now) {
        guard latest.map({ $0.takenAt <= screen.takenAt }) ?? true else { return }
        var screen = screen
        (screen.screenshot, screen.signs) = (nil, nil) // large, and not needed
        // Most looks find nothing new, and then nothing has to be searched for.
        let same = latest.flatMap { $0.looksSame(as: screen) ? $0.generation : nil }
        latest = screen
        for i in items.indices {
            if let same, items[i].anchor?.screen.generation == same, items[i].missingSince == nil {
                if case .element(let id)? = items[i].anchor?.target { items[i].anchor?.target = .element(ElementID(generation: screen.generation, index: id.index)) }
                items[i].anchor?.screen = screen
            } else { items[i] = Self.follow(items[i], on: screen, now) }
        }
        expire(at: now)
    }

    public mutating func expire(at now: ContinuousClock.Instant = .now) { items = items.filter { ends($0) > now } }

    /// One of them, or all.
    public mutating func erase(_ id: Mark.ID?) { items.removeAll { id == nil || $0.mark.id == id } }

    /// Nothing from the last task may be taken for a part of the new one. A colour the person asked for stays.
    public mutating func startTask() { items = [] }

    /// Long enough to notice the bubble and read it slowly.
    public static func readingTime(_ text: String) -> Duration { .milliseconds(min(4_000 + 80 * text.count, 45_000)) }

    private func ends(_ item: Item) -> ContinuousClock.Instant { item.missingSince.map { min(item.until, $0 + Self.patience) } ?? item.until }

    /// The control at a point. `isWhole` means all of it, if it is small enough to be what was meant.
    private static func anchor(_ p: Point<ScreenSpace>, _ part: Rect<ScreenSpace>, isWhole: Bool, on screen: Snapshot) -> Anchor {
        guard let e = screen.element(at: p), let frame = e.frame else { return Anchor(target: .point(p), screen: screen, part: part) }
        return Anchor(target: .element(e.id), screen: screen, part: isWhole && frame.size.height <= 64 ? nil : part.moved(x: -frame.minX, y: -frame.minY))
    }

    private mutating func add(_ mark: Mark, _ anchor: Anchor?, _ until: ContinuousClock.Instant, _ now: ContinuousClock.Instant) {
        lastID += 1
        var new = Item(mark: mark, until: until, anchor: anchor)
        new.anchor?.screen.screenshot = nil
        new.anchor?.screen.signs = nil
        new.mark.id = lastID
        new.mark.color = color
        // The model may have looked at an older screen than the one that is there by now.
        if let latest, anchor.map({ $0.screen.takenAt < latest.takenAt }) ?? false { new = Self.follow(new, on: latest, now) }
        if let old = items.firstIndex(where: { $0.isReplaced(by: new) }) {
            new.mark.id = items[old].mark.id
            items[old] = new
        } else {
            items.append(new)
            items.removeFirst(max(0, items.count - Self.most))
        }
    }

    private static func follow(_ item: Item, on screen: Snapshot, _ now: ContinuousClock.Instant) -> Item {
        guard let anchor = item.anchor, anchor.screen.takenAt < screen.takenAt else { return item }
        var item = item
        if let target = screen.rebind(anchor.target, from: anchor.screen) {
            var new = anchor
            new.target = target
            if let frame = new.frame(in: screen) {
                new.screen = screen
                if let old = item.mark.frame {
                    item.mark.points = item.mark.points.map { Point(x: $0.x + frame.minX - old.minX, y: $0.y + frame.minY - old.minY) }
                }
                item.mark.frame = frame
                item.anchor = new
                item.missingSince = nil
                return item
            }
        }
        // What an incomplete reading does not list may well be there, unless something else is.
        if !(screen.isPartial && screen.app.isSameWindow(as: anchor.screen.app) && !isTaken(item, on: screen)) { item.missingSince = item.missingSince ?? now }
        return item
    }

    /// Whether the smallest thing at the mark is one that was not around its target before.
    private static func isTaken(_ item: Item, on screen: Snapshot) -> Bool {
        guard let anchor = item.anchor, let place = item.mark.frame?.center, let now = screen.element(at: place) else { return false }
        return !anchor.screen.elements.contains { .element($0.id) != anchor.target && $0.frame?.contains(place) == true && Look($0).isLike(Look(now)) }
    }
}

extension Rect {
    fileprivate func including(_ p: Point<Space>) -> Rect {
        let x = min(minX, p.x), y = min(minY, p.y)
        return Rect(x: x, y: y, width: max(maxX, p.x) - x, height: max(maxY, p.y) - y)
    }
}
