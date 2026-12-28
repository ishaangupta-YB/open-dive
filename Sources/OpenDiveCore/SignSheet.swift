import Foundation

/// Controls without a name, cut out of the picture that is sent, enlarged, each in a frame with its number in the list. A model that sees
/// twenty small signs in a big picture hits the wrong one in four of ten cases (DiveMac, 2026-12-27); from this sheet it reads the number.
///
/// With the numbers beside the signs and no frames it read the number of the neighbour.
///
/// Made only from the picture that is sent anyway, so nothing can be on it that was covered there.
public struct SignSheet: Sendable, Hashable {
    public var data: Data, mimeType: String, size: Size
    public init(data: Data, mimeType: String, size: Size) { (self.data, self.mimeType, self.size) = (data, mimeType, size) }

    /// What gets on the sheet, and where: all in pixels of the sheet, `source` in pixels of the picture.
    public struct Layout: Sendable, Hashable {
        /// `x` to `height` is the sign. `frame` holds it and, below it, the number.
        public struct Cell: Sendable, Hashable { public var number: Int, source: Rect<ImageSpace>, x: Double, y: Double, width: Double, height: Double, frame: Rect<ImageSpace> }
        public var cells: [Cell], width: Double, height: Double
    }
    public static let labelHeight = 26.0
    private static let enlarged = 3.0, gap = 10.0, inset = 6.0, least = 60.0, width = 1200.0, most = 60

    /// Nil when every control has a name, which is how it should be. `larger` is the same picture with more pixels, when there is one.
    public static func layout(of s: Snapshot, from larger: Viewport? = nil) -> Layout? {
        guard let view = larger ?? s.screenshot?.viewport else { return nil }
        let signs = s.elements.compactMap { e -> (Int, Rect<ImageSpace>, Size)? in
            guard pressed.contains(e.role) || toggled.contains(e.role) && max(e.frame?.size.width ?? 0, e.frame?.size.height ?? 0) > 17, !window.contains(e.subrole), !e.isSecure, e.label.allSatisfy(\.isWhitespace), let f = e.frame, view.screen.contains(f),
                  (6...64).contains(f.size.width), (6...64).contains(f.size.height) else { return nil }
            let a = view.toImage(Point(x: f.minX - 1, y: f.minY - 1)), b = view.toImage(Point(x: f.maxX + 1, y: f.maxY + 1))
            return (s.number(of: e), Rect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y), Size(width: (f.size.width * enlarged).rounded(), height: (f.size.height * enlarged).rounded()))
        }
        guard !signs.isEmpty else { return nil }
        var cells: [Layout.Cell] = [], x = gap, y = gap, high = 0.0, wide = 0.0
        for (number, source, size) in signs.prefix(most) {
            let box = Size(width: max(size.width, least) + 2 * inset, height: size.height + 2 * inset + labelHeight)
            if x + box.width + gap > width { (x, y, high) = (gap, y + high + gap, 0) }
            cells.append(.init(number: number, source: source, x: x + (box.width - size.width) / 2, y: y + inset, width: size.width, height: size.height,
                               frame: Rect(x: x, y: y, width: box.width, height: box.height)))
            x += box.width + gap
            (high, wide) = (max(high, box.height), max(wide, x))
        }
        return Layout(cells: cells, width: wide, height: y + high + gap)
    }

    /// The three buttons of a window are known to everybody.
    private static let pressed: Set<String> = ["Button", "MenuButton", "PopUpButton", "Link"]
    /// An empty box looks the same as every other. But "bold" in a toolbar is a box too, only larger.
    private static let toggled: Set<String> = ["CheckBox", "RadioButton"]
    private static let window: Set<String> = ["CloseButton", "MinimizeButton", "FullScreenButton", "ZoomButton", "Switch"]
}
