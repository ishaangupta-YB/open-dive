import Foundation

/// Where everything on the overlay goes. Words are never put over what they are about, nor off the screen, and stay
/// on the side they are on while that works, so that nothing jumps about.
public struct OverlayLayout: Sendable, Hashable {
    /// `reply` is what the agent says as a whole, and `bubble` something it says about one place.
    public enum Style: Sendable, Hashable { case reply, bubble, label, badge, step }

    public struct Item: Sendable, Hashable, Identifiable {
        public var mark: Mark
        public var id: Mark.ID { mark.id }
        public var style: Style
        /// Drawn around the target. Nil for shapes that have none.
        public var outline: Rect<ScreenSpace>?
        /// Around the words, or where an arrow without words begins.
        public var box: Rect<ScreenSpace>?
        /// The line or tail that leads from the words to the target.
        public var link: Link?
        public var hasWords: Bool { !mark.text.isEmpty || mark.shape == .step }
        fileprivate var slot: Slot?
    }

    public struct Link: Sendable, Hashable {
        public var from: Point<ScreenSpace>, to: Point<ScreenSpace>
        public var length: Double { hypot(to.x - from.x, to.y - from.y) }
    }

    /// What the agent says, as a bubble. It grows while words arrive.
    public struct Reply: Sendable, Hashable {
        public var text: String, color: Mark.Color?
        public init(text: String, color: Mark.Color? = nil) { self.text = text; self.color = color }
    }

    /// The reply's id. Marks count from one.
    public static let replyID: Mark.ID = 0

    public var items: [Item] = []
    public init() {}

    /// - Parameters:
    ///   - keepClear: our own windows, where they matter more than a mark's words.
    ///   - measure: the size of words with everything around them.
    public init(marks: [Mark], reply: Reply?, cursor: Point<ScreenSpace>?, on screens: ScreenLayout, keepClear: [Rect<ScreenSpace>] = [], after old: OverlayLayout = OverlayLayout(),
                measure: (_ text: String, _ style: Style, _ number: Int?) -> Size) {
        let hand = cursor.map { Rect<ScreenSpace>(x: $0.x - 24, y: $0.y - 24, width: 48, height: 48) }
        let targets = marks.compactMap { m in m.frame.flatMap { Self.outline(of: m.shape, around: $0) ?? $0 } }
        var taken: [(Rect<ScreenSpace>, Double)] = keepClear.map { ($0, 5) }
        taken += targets.map { ($0, 3) }
        if let hand { taken.append((hand, 1)) }
        // Where the agent works, or else where it points.
        let working = (hand ?? targets.first).flatMap(screens.display(showing:)) ?? screens.displays[0]

        for mark in marks {
            var item = Item(mark: mark, style: mark.shape == .bubble ? .bubble : mark.shape == .badge ? .badge : mark.shape == .step ? .step : .label)
            if mark.shape == .line { item.outline = mark.frame } else if let target = mark.frame {
                guard let display = screens.display(showing: target) else { continue }
                // An outline just past the edge of the screen would show nothing.
                item.outline = Self.outline(of: mark.shape, around: target).flatMap { $0.intersection(display.frame.grown(by: -3)) }
            }
            if item.hasWords || mark.shape == .arrow {
                let size = item.hasWords ? measure(mark.text, item.style, mark.number) : Size(width: 10, height: 10)
                let around = mark.frame.map { frame in item.outline.map { $0.union(frame) } ?? frame }, area = (around.flatMap(screens.display(showing:)) ?? working).usable
                let gap = switch mark.shape { case .arrow: 52.0; case .bubble: 16.0; case .badge: 5.0; default: 9.0 }
                let place = Self.place(size, near: around, gap: gap, in: area, taken, keeping: old.items.first { $0.id == mark.id }?.slot,
                                       from: mark.shape == .badge ? .topRight : mark.shape == .step ? .left : .above)
                (item.box, item.slot) = place
                taken.append((place.0.grown(by: 4), 4))
                if let around, place.0.intersection(around) == nil, mark.shape == .arrow || item.style == .bubble || Self.gapBetween(place.0, around) > 24 { item.link = Self.link(from: place.0, to: around) }
            }
            items.append(item)
        }
        if let reply, !reply.text.isEmpty {
            let near = hand ?? targets.first, text = Self.newest(reply.text)
            var item = Item(mark: Mark(id: Self.replyID, shape: .bubble, text: text, frame: near, color: reply.color), style: .reply)
            let place = Self.place(measure(text, .reply, nil), near: near, gap: 14, in: working.usable, taken, keeping: old.items.first { $0.id == Self.replyID }?.slot, from: .above)
            (item.box, item.slot) = place
            if let near, place.0.intersection(near) == nil { item.link = Self.link(from: place.0, to: near) }
            items.append(item)
        }
    }

    // MARK: Shapes

    static func outline(of shape: Mark.Shape, around target: Rect<ScreenSpace>) -> Rect<ScreenSpace>? {
        switch shape {
        case .circle: target.grown(x: 10, y: 8)
        case .box, .step: target.grown(by: 5)
        case .underline: Rect(x: target.minX, y: target.maxY + 2, width: target.size.width, height: 4)
        case .line: target
        case .arrow, .bubble, .badge: nil
        }
    }

    private static func gapBetween(_ a: Rect<ScreenSpace>, _ b: Rect<ScreenSpace>) -> Double { link(from: a, to: b, short: 0).length }

    /// The shortest way from one to the other, ending a little before it.
    private static func link(from box: Rect<ScreenSpace>, to target: Rect<ScreenSpace>, short: Double = 5) -> Link {
        func inner(_ r: Rect<ScreenSpace>, _ d: Double) -> Rect<ScreenSpace> { r.grown(x: -min(d, r.size.width / 2), y: -min(d, r.size.height / 2)) }
        let aim = inner(target, 12).closest(to: box.center), start = inner(box, 16).closest(to: aim)
        // Both are pulled to the edges, so that the line meets neither corner.
        let from = edge(of: box, from: start, to: aim), to = edge(of: target, from: aim, to: start)
        let length = max(hypot(to.x - from.x, to.y - from.y), 0.001), cut = min(short, length / 2) / length
        return Link(from: from, to: Point(x: to.x + (from.x - to.x) * cut, y: to.y + (from.y - to.y) * cut))
    }

    /// Where the way from a point inside to one outside leaves the rectangle.
    private static func edge(of r: Rect<ScreenSpace>, from a: Point<ScreenSpace>, to b: Point<ScreenSpace>) -> Point<ScreenSpace> {
        var t = 1.0
        if b.x > r.maxX { t = min(t, (r.maxX - a.x) / (b.x - a.x)) } else if b.x < r.minX { t = min(t, (r.minX - a.x) / (b.x - a.x)) }
        if b.y > r.maxY { t = min(t, (r.maxY - a.y) / (b.y - a.y)) } else if b.y < r.minY { t = min(t, (r.minY - a.y) / (b.y - a.y)) }
        return Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
    }

    // MARK: Words

    fileprivate struct Slot: Sendable, Hashable { var side: Side, align: Int, far: Int }
    fileprivate enum Side: Int, Sendable, CaseIterable { case above, below, right, left }
    fileprivate enum Preference { case above, left, topRight }

    /// The best free place next to `target`: close, inside `area`, and over as little as possible of what is `taken`.
    private static func place(_ size: Size, near target: Rect<ScreenSpace>?, gap: Double, in area: Rect<ScreenSpace>, _ taken: [(Rect<ScreenSpace>, Double)], keeping old: Slot?,
                              from preference: Preference) -> (Rect<ScreenSpace>, Slot?) {
        func box(_ x: Double, _ y: Double) -> Rect<ScreenSpace> { Rect(x: x, y: y, width: size.width, height: size.height) }
        func slid(_ r: Rect<ScreenSpace>) -> Rect<ScreenSpace> {
            box(max(area.minX + 8, min(r.minX, area.maxX - 8 - size.width)), max(area.minY + 8, min(r.minY, area.maxY - 8 - size.height)))
        }
        func covered(_ r: Rect<ScreenSpace>) -> Double { taken.reduce(0) { $0 + $1.1 * r.shared(with: $1.0) } / (size.width * size.height) * 1_000 }
        guard let target else {
            // Scores stand in the upper right corner, words at the bottom, one after the other.
            let step = size.height + 10, isBadge = preference == .topRight
            let all = (0..<max(1, Int((area.size.height - 24) / step))).map { i in
                slid(isBadge ? box(area.maxX - 16 - size.width, area.minY + 12 + Double(i) * step) : box(area.center.x - size.width / 2, area.maxY - 28 - size.height - Double(i) * step))
            }
            return (all.enumerated().min { covered($0.1) + Double($0.0) < covered($1.1) + Double($1.0) }!.1, nil)
        }

        let order: [Side] = switch preference { case .above, .topRight: [.above, .below, .right, .left]; case .left: [.left, .above, .below, .right] }
        var best: (cost: Double, box: Rect<ScreenSpace>, slot: Slot?)?
        func consider(_ r: Rect<ScreenSpace>, _ cost: Double, _ slot: Slot?) { if best.map({ cost < $0.cost }) ?? true { best = (cost, r, slot) } }
        for far in [0, 1, 2, 3, -1] { // the last is as close as it can be, for when there is no room otherwise
            for (rank, side) in order.enumerated() {
                let d = far < 0 ? 1 : gap + Double(far) * (side == .above || side == .below ? size.height + 8 : 40)
                for align in 0..<3 {
                    // In the middle first, except for a badge, which sits on the right shoulder.
                    let along = preference == .topRight ? [1, 0.5, 0][align] : [0.5, 0, 1][align]
                    let x = target.minX + (target.size.width - size.width) * along, y = target.minY + (target.size.height - size.height) * along
                    let r = switch side {
                    case .above: box(x, target.minY - d - size.height)
                    case .below: box(x, target.maxY + d)
                    case .right: box(target.maxX + d, y)
                    case .left: box(target.minX - d - size.width, y)
                    }
                    let inside = slid(r)
                    // It may be pushed along the side, but not towards the target.
                    let isClear = switch side { case .above: inside.minY <= r.minY; case .below: inside.minY >= r.minY; case .right: inside.minX >= r.minX; case .left: inside.minX <= r.minX }
                    guard isClear else { continue }
                    let slot = Slot(side: side, align: align, far: far)
                    consider(inside, covered(inside) + Double((far < 0 ? 10 : far) * 60 + rank * 12 + align * 3) - (slot == old ? 50 : 0), slot)
                }
            }
        }
        if let best { return (best.box, best.slot) }
        // The target fills the screen. Then the corner that hides least of it.
        for x in [area.maxX, area.minX] { for y in [area.maxY, area.minY] { let r = slid(box(x, y)); consider(r, covered(r) + r.shared(with: target), nil) } }
        return (best!.box, nil)
    }

    /// The end of a long reply; all of it is in the bar. Cut in large steps, or every new word would move the others.
    static func newest(_ text: String) -> String {
        let text = ScreenText.clean(text), limit = 320, step = 160
        guard text.count > limit else { return text }
        let cut = text.dropFirst((text.count - limit + step - 1) / step * step)
        return "…" + (cut.firstIndex(of: " ").map { cut[cut.index(after: $0)...] } ?? cut)
    }

    // MARK: Clearing

    public static let buttonSize = 22.0

    /// The mark whose words, or whose corner, the pointer is at. Never while it is over what the mark points at.
    public func item(at p: Point<ScreenSpace>) -> Item? {
        items.last { item in
            if item.mark.frame?.contains(p) == true, item.style != .reply { return false }
            return item.hasWords && item.box?.contains(p) == true || Self.corner(of: item).map { Rect(x: $0.x, y: $0.y, width: 0, height: 0).grown(by: 14).contains(p) } ?? false
        }
    }

    private static func corner(of item: Item) -> Point<ScreenSpace>? { (item.hasWords ? item.box : item.outline ?? item.box).map { Point(x: $0.maxX, y: $0.minY) } }

    /// Where the X for a mark goes: at its corner, never under the pointer, because a click there was meant for
    /// what is below, and never over the target. Over that of another mark only if there is no other place.
    public func button(for item: Item, pointer: Point<ScreenSpace>, on screens: ScreenLayout) -> Rect<ScreenSpace>? {
        guard let corner = Self.corner(of: item) else { return nil }
        let s = Self.buttonSize, target = item.style == .reply ? nil : item.mark.frame, targets = items.filter { $0.style != .reply && $0.mark.shape != .line }.compactMap(\.mark.frame)
        var second: Rect<ScreenSpace>?
        for (dx, dy) in [(0.0, 0.0), (0, -s - 4), (s + 4, 0), (s + 4, -s - 4), (-s - 4, -s / 2 - 2), (0, s + 4), (-s - 4, s + 4), (s + 4, s / 2 + 2)] {
            let r = Rect<ScreenSpace>(x: corner.x - s / 2 + dx, y: corner.y - s / 2 + dy, width: s, height: s)
            if !r.grown(by: 3).contains(pointer), target.map({ r.intersection($0) == nil }) ?? true, screens.displays.contains(where: { $0.frame.contains(r) }) {
                if targets.allSatisfy({ r.intersection($0) == nil }) { return r }
                second = second ?? r
            }
        }
        return second
    }
}
