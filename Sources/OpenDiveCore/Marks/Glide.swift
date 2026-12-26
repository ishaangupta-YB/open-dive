import Foundation

/// How the agent's pointer gets from one place to the next: the way a hand moves, gently off and still more gently to rest,
/// a little off the straight line. One that is sent elsewhere on its way bends there and never stops dead. The overlay draws it
/// and the driver waits for it, so that nothing happens anywhere before the person has seen the pointer arrive.
public struct Glide: Sendable, Hashable {
    public let from: Point<ScreenSpace>, to: Point<ScreenSpace>
    /// Seconds.
    public let duration: Double
    private let start: Point<ScreenSpace>, bow: Point<ScreenSpace>

    /// - Parameter velocity: points a second it has already.
    public init(from: Point<ScreenSpace>, to: Point<ScreenSpace>, velocity: Point<ScreenSpace> = Point(x: 0, y: 0), pace: Preferences.Pace = .balanced) {
        let dx = to.x - from.x, dy = to.y - from.y, way = hypot(dx, dy)
        (self.from, self.to) = (from, to)
        duration = Self.duration(way, pace)
        // More speed than the way needs would carry it past its goal and back.
        let time = duration / Self.settling, speed = hypot(velocity.x, velocity.y) * time, most = speed > 0 ? min(1, 3 * way / speed) * time : 0
        start = Point(x: velocity.x * most, y: velocity.y * most)
        // To the same side of the way each time, as a wrist turns.
        let bend = way > 0 ? min(way * 0.09, 34) / way : 0
        bow = Point(x: dy * bend, y: -dx * bend)
    }

    /// More than 1 puts the fastest moment before the middle and leaves more of the time for coming to rest, as a hand does.
    private static let settling = 1.25

    /// Longer for longer ways, but far from proportionally: people are used to that from their own hand.
    public static func duration(_ way: Double, _ pace: Preferences.Pace) -> Double {
        guard way > 0.5 else { return 0 }
        let factor = switch pace { case .deliberate: 1.5; case .balanced: 1.0; case .fast: 0.6 }
        return min(0.30 + 0.12 * log2(1 + way / 90), 0.90) * factor
    }

    /// `t` runs from 0 to 1.
    public func place(at t: Double) -> Point<ScreenSpace> {
        let t = 1 - pow(1 - min(max(t, 0), 1), Self.settling), t3 = t * t * t, side = 16 * t * t * (1 - t) * (1 - t)
        // The one polynomial of its degree that begins with the given speed, ends with none, and never jerks at either end.
        func along(_ a: Double, _ b: Double, _ v: Double) -> Double { a + v * t + t3 * ((10 * (b - a) - 6 * v) + t * ((8 * v - 15 * (b - a)) + t * (6 * (b - a) - 3 * v))) }
        return Point(x: along(from.x, to.x, start.x) + bow.x * side, y: along(from.y, to.y, start.y) + bow.y * side)
    }

    /// Points a second.
    public func velocity(at t: Double) -> Point<ScreenSpace> {
        guard duration > 0, t < 1 else { return Point(x: 0, y: 0) }
        let h = 0.002, a = place(at: t - h), b = place(at: t + h), time = (min(t + h, 1) - max(t - h, 0)) * duration
        return Point(x: (b.x - a.x) / time, y: (b.y - a.y) / time)
    }
}
