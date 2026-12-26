import Foundation

/// The app's sign: a pointer that dives. Above the water it is white, below it takes the colour of the water.
/// These numbers are the only place its shape is written down: `AppMark` draws from them, and `scripts/make-logo.py`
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

    /// The pointer: tip, wing, notch, wing. Join them with arcs of the radii given.
    public static let pointer: [Corner] = {
        let a = direction * .pi / 180, along = (x: cos(a), y: sin(a))
        func at(_ l: Double, _ side: Double, _ r: Double) -> Corner {
            Corner(x: middleX + length * (l * along.x - side * along.y), y: middleY + length * (l * along.y + side * along.x), radius: r * length)
        }
        return [at(0.5, 0, tipRadius), at(-0.5, halfWidth, wingRadius), at(0.5 - notch, 0, notchRadius), at(-0.5, -halfWidth, wingRadius)]
    }()

    /// The wave from the left edge to the right one, as two cubic curves: start, then control, control, end, twice.
    public static let wave: [(x: Double, y: Double)] = [
        (0, water), (0.1875, water - swing), (0.3125, water - swing), (0.5, water), (0.6875, water + swing), (0.8125, water + swing), (1, water),
    ]

    /// Flat colours, the same in light and dark: an icon does not change with the window.
    public static let sky = Theme.color(.primary, .light), sea = Theme.color(.foreground, .light)
    public static let above = Theme.color(.primaryForeground, .light), below = Theme.color(.accent, .light)
}
