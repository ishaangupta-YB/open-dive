import Foundation

/// The app's sign: a pointer that dives. Above the water it is white, below it takes the colour of the water.
/// These numbers are the only place its shape is written down: `AppMark`, the menu bar and the pointer on the screen draw from them, and `scripts/make-logo.py`
/// reads them to write the files in Resources/Brand. Measured in parts of the tile's side, y down.
public enum Logo {
    public struct Corner: Sendable, Hashable { public var x: Double, y: Double, radius: Double }
    /// Degrees from the x axis. 90 is straight down.
    static let direction = 124.0
    static let length = 0.74, halfWidth = 0.375, notch = 0.79
    static let middleX = 0.455, middleY = 0.525
    static let tipRadius = 0.045, wingRadius = 0.062, notchRadius = 0.045
    /// Height of the water at the left and right edge and in the middle, and how far the wave swings from it.
    public static let water = 0.485, swing = 0.030
    /// Corner radius of the tile, drawn with continuous corners.
    public static let tileRadius = 0.225

    /// The one arrow of this app: tip, wing, notch, wing, with the corner of its tip at zero. Join them with arcs of the
    /// radii given. Everything that shows an arrow of ours turns, moves and sizes this one.
    static func arrow(toward degrees: Double, length: Double) -> [Corner] {
        let a = degrees * .pi / 180, along = (x: cos(a), y: sin(a))
        func at(_ back: Double, _ side: Double, _ r: Double) -> Corner {
            Corner(x: length * (-back * along.x - side * along.y), y: length * (-back * along.y + side * along.x), radius: r * length)
        }
        return [at(0, 0, tipRadius), at(1, halfWidth, wingRadius), at(notch, 0, notchRadius), at(1, -halfWidth, wingRadius)]
    }

    /// On the tile, where it dives.
    public static let pointer: [Corner] = {
        let all = arrow(toward: direction, length: length), a = direction * .pi / 180
        return all.map { Corner(x: middleX + length / 2 * cos(a) + $0.x, y: middleY + length / 2 * sin(a) + $0.y, radius: $0.radius) }
    }()

    /// The sign without its tile: the same diver, as large as a square of 1 allows, and in its middle.
    public static let glyph: [Corner] = {
        let all = arrow(toward: direction, length: 1), b = bounds(all), k = 1 / max(b.width, b.height)
        return all.map { Corner(x: 0.5 + ($0.x - b.x - b.width / 2) * k, y: 0.5 + ($0.y - b.y - b.height / 2) * k, radius: $0.radius * k) }
    }()

    /// The agent's pointer on the screen: the same shape, turned until its tip shows up and to the left, at zero, like the system's.
    public static let cursor: [Corner] = {
        let all = arrow(toward: 225, length: 1), b = bounds(all), k = 0.95 / max(b.x + b.width, b.y + b.height)
        return all.map { Corner(x: $0.x * k, y: $0.y * k, radius: $0.radius * k) }
    }()

    /// What is seen of a shape: of each outer corner only the circle that rounds it. The third one is the notch and lies inside.
    static func bounds(_ c: [Corner]) -> (x: Double, y: Double, width: Double, height: Double) {
        let circles = [0, 1, 3].map { i -> Corner in
            func toward(_ q: Corner) -> (x: Double, y: Double) { let d = hypot(q.x - c[i].x, q.y - c[i].y); return ((q.x - c[i].x) / d, (q.y - c[i].y) / d) }
            let a = toward(c[(i + 3) % 4]), b = toward(c[(i + 1) % 4]), middle = (x: a.x + b.x, y: a.y + b.y), long = hypot(middle.x, middle.y)
            let away = c[i].radius / sin(acos(a.x * b.x + a.y * b.y) / 2)
            return Corner(x: c[i].x + middle.x / long * away, y: c[i].y + middle.y / long * away, radius: c[i].radius)
        }
        let left = circles.map { $0.x - $0.radius }.min()!, top = circles.map { $0.y - $0.radius }.min()!
        return (left, top, circles.map { $0.x + $0.radius }.max()! - left, circles.map { $0.y + $0.radius }.max()! - top)
    }

    /// What stands beside the diver in the menu bar, so that a state can be told without colour. Ready has none.
    public enum Sign: Sendable, Hashable, CaseIterable {
        case none, listening, working, paused, needsYou, recording

        public init(_ state: SessionState) {
            self = switch state.phase {
            // Whoever is recorded has to know it, whatever else goes on.
            case _ where state.isRecording: .recording
            case .review, .failed: .needsYou
            case _ where state.hearing != nil: .listening
            case .listening: .listening
            case .working: .working
            case .paused: .paused
            case .idle: .none
            }
        }
    }

    /// The wave from the left edge to the right one, as two cubic curves: start, then control, control, end, twice.
    public static let wave: [(x: Double, y: Double)] = [
        (0, water), (0.1875, water - swing), (0.3125, water - swing), (0.5, water), (0.6875, water + swing), (0.8125, water + swing), (1, water),
    ]

    /// Flat colours, the same in light and dark: an icon does not change with the window.
    public static let sky = Theme.color(.primary, .light), sea = Theme.color(.foreground, .light)
    public static let above = Theme.color(.primaryForeground, .light), below = Theme.color(.accent, .light)
}
