/// Coordinate spaces are types, so a model's pixel can never be posted as a screen point by mistake.
public protocol CoordinateSpace: Sendable {}

/// Global display points, origin at the top left of the primary display. What macOS input APIs take.
public enum ScreenSpace: CoordinateSpace {}
/// Pixels of the exact image that was sent to the model.
public enum ImageSpace: CoordinateSpace {}

public struct Point<Space: CoordinateSpace>: Hashable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public struct Size: Hashable, Sendable, Codable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
    public var isEmpty: Bool { !(width > 0 && height > 0) }
}

public struct Rect<Space: CoordinateSpace>: Hashable, Sendable, Codable {
    public var origin: Point<Space>
    public var size: Size
    public init(x: Double, y: Double, width: Double, height: Double) {
        origin = Point(x: x, y: y)
        size = Size(width: width, height: height)
    }

    public var minX: Double { origin.x }
    public var minY: Double { origin.y }
    public var maxX: Double { origin.x + size.width }
    public var maxY: Double { origin.y + size.height }
    public var center: Point<Space> { Point(x: origin.x + size.width / 2, y: origin.y + size.height / 2) }

    public func contains(_ p: Point<Space>) -> Bool {
        p.x >= minX && p.x < maxX && p.y >= minY && p.y < maxY
    }

    /// The same place, apart from rounding.
    public func isClose(to other: Rect) -> Bool {
        abs(minX - other.minX) <= 2 && abs(minY - other.minY) <= 2 && abs(maxX - other.maxX) <= 2 && abs(maxY - other.maxY) <= 2
    }

    public func intersection(_ other: Rect) -> Rect? {
        let x0 = max(minX, other.minX), y0 = max(minY, other.minY)
        let x1 = min(maxX, other.maxX), y1 = min(maxY, other.maxY)
        guard x1 > x0, y1 > y0 else { return nil }
        return Rect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }
}

/// How a model expresses coordinates in its tool calls.
public enum CoordinateConvention: Sendable, Hashable, Codable {
    /// Pixels of the image we sent.
    case imagePixels
    /// A 0...`max` grid over the image, whatever its aspect ratio (1000 for Gemini and several Qwen models).
    case normalized(max: Double)
}

/// Ties one screenshot to the area of the desktop it shows. The only place where spaces convert.
public struct Viewport: Hashable, Sendable, Codable {
    public let screen: Rect<ScreenSpace>
    public let image: Size

    /// Returns nil for an empty screen area or image, which would make every conversion meaningless.
    public init?(screen: Rect<ScreenSpace>, image: Size) {
        guard !screen.size.isEmpty, !image.isEmpty else { return nil }
        self.screen = screen
        self.image = image
    }

    public func toScreen(_ p: Point<ImageSpace>) -> Point<ScreenSpace> {
        Point(x: screen.minX + p.x / image.width * screen.size.width,
              y: screen.minY + p.y / image.height * screen.size.height)
    }

    public func toImage(_ p: Point<ScreenSpace>) -> Point<ImageSpace> {
        Point(x: (p.x - screen.minX) / screen.size.width * image.width,
              y: (p.y - screen.minY) / screen.size.height * image.height)
    }

    /// Converts raw model output. A coordinate outside the image is an error, not something to clamp:
    /// clamping turns a hallucinated location into a confident click on the wrong thing.
    public func resolve(x: Double, y: Double, convention: CoordinateConvention) throws(CoordinateError) -> Point<ScreenSpace> {
        guard x.isFinite, y.isFinite else { throw .notFinite }
        let p: Point<ImageSpace>
        switch convention {
        case .imagePixels:
            p = Point(x: x, y: y)
        case .normalized(let max):
            guard max > 0 else { throw .outsideImage(x: x, y: y) }
            p = Point(x: x / max * image.width, y: y / max * image.height)
        }
        guard p.x >= 0, p.y >= 0, p.x <= image.width, p.y <= image.height else { throw .outsideImage(x: x, y: y) }
        // The far edge belongs to the last pixel; otherwise it lands on the neighbouring display.
        let inside = Point<ImageSpace>(x: min(p.x, image.width - 0.5), y: min(p.y, image.height - 0.5))
        return toScreen(inside)
    }

    /// Largest image that fits the limits without enlarging and without changing the aspect ratio.
    public static func fittedImageSize(for source: Size, maxLongEdge: Double, maxPixels: Double) -> Size {
        guard !source.isEmpty else { return source }
        let byEdge = maxLongEdge / max(source.width, source.height)
        let byArea = (maxPixels / (source.width * source.height)).squareRoot()
        let scale = min(1, byEdge, byArea)
        return Size(width: max(1, (source.width * scale).rounded(.down)),
                    height: max(1, (source.height * scale).rounded(.down)))
    }
}

public enum CoordinateError: Error, Hashable, Sendable {
    case notFinite
    case outsideImage(x: Double, y: Double)
}
