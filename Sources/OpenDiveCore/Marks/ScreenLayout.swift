/// AppKit's coordinates for windows: the origin is at the bottom left of the main display and y goes up.
public enum WindowSpace: CoordinateSpace {}

/// The displays as the overlay needs them, and the only place where window and screen coordinates convert.
public struct ScreenLayout: Sendable, Hashable {
    public struct Display: Sendable, Hashable {
        public var id: UInt32
        public var frame: Rect<ScreenSpace>
        /// Without the menu bar and the Dock.
        public var usable: Rect<ScreenSpace>
        public init(id: UInt32, frame: Rect<ScreenSpace>, usable: Rect<ScreenSpace>? = nil) { self.id = id; self.frame = frame; self.usable = usable ?? frame }
    }

    /// The main one, which has the menu bar, comes first.
    public private(set) var displays: [Display]
    private var height: Double { displays[0].frame.size.height }

    /// From what AppKit says. Nil while there is no display, as when a laptop is closed.
    public init?(_ screens: [(id: UInt32, frame: Rect<WindowSpace>, usable: Rect<WindowSpace>)]) {
        // AppKit puts the main display at zero, and every other one is measured from there.
        guard let main = screens.firstIndex(where: { $0.frame.origin == Point(x: 0, y: 0) }) ?? screens.indices.first else { return nil }
        let top = screens[main].frame.maxY
        displays = ([screens[main]] + screens[..<main] + screens[(main + 1)...]).map {
            Display(id: $0.id, frame: Self.flip($0.frame, top), usable: Self.flip($0.usable, top))
        }
    }

    public init(_ displays: [Display]) { precondition(!displays.isEmpty); self.displays = displays }

    public func window(_ r: Rect<ScreenSpace>) -> Rect<WindowSpace> { Self.flip(r, height) }
    public func screen(_ r: Rect<WindowSpace>) -> Rect<ScreenSpace> { Self.flip(r, height) }
    public func screen(_ p: Point<WindowSpace>) -> Point<ScreenSpace> { Point(x: p.x, y: height - p.y) }

    private static func flip<A, B>(_ r: Rect<A>, _ height: Double) -> Rect<B> { Rect(x: r.minX, y: height - r.maxY, width: r.size.width, height: r.size.height) }

    /// The display that shows most of it. Nil when none shows any.
    func display(showing r: Rect<ScreenSpace>) -> Display? {
        let shown = displays.map { d in r.size.isEmpty ? (d.frame.contains(r.center) ? 1 : 0) : r.shared(with: d.frame) }
        guard let most = shown.max(), most > 0 else { return nil }
        return displays[shown.firstIndex(of: most)!]
    }
}

extension Rect {
    func moved(x: Double, y: Double) -> Rect { Rect(x: minX + x, y: minY + y, width: size.width, height: size.height) }
    func grown(by d: Double) -> Rect { grown(x: d, y: d) }
    func grown(x: Double, y: Double) -> Rect { Rect(x: minX - x, y: minY - y, width: size.width + 2 * x, height: size.height + 2 * y) }
    func contains(_ r: Rect) -> Bool { r.minX >= minX && r.minY >= minY && r.maxX <= maxX && r.maxY <= maxY }
    func union(_ r: Rect) -> Rect { let x = min(minX, r.minX), y = min(minY, r.minY); return Rect(x: x, y: y, width: max(maxX, r.maxX) - x, height: max(maxY, r.maxY) - y) }
    func shared(with r: Rect) -> Double { intersection(r).map { $0.size.width * $0.size.height } ?? 0 }
    /// The point inside that is closest to `p`.
    func closest(to p: Point<Space>) -> Point<Space> { Point(x: min(max(p.x, minX), maxX), y: min(max(p.y, minY), maxY)) }
}
