import OpenDiveCore

/// Clicks as many targets as possible without a model, to measure the driver alone.
public struct Grid: Codable, Sendable {
    public var mode: String
    public var seconds: Double
    public var hits: Int, misses: Int
    public var hitRate: Rate
    public var clicksPerSecond: Double
    /// Distance of the hits from the middle of the target, in points. The target is 64 wide.
    public var meanOffset: Double, worstOffset: Double
    public var look: Spread?, click: Spread?

    /// `still`: a target on a grid of 48 cells jumps after every hit. `drifting`: it also moves at 60 points a second,
    /// so an old position is a miss. Clicks go to coordinates, since an accessibility press cannot miss.
    public static func run(_ mode: String, speed: Double, for duration: Duration, driver: any DesktopDriver, page: FixturePage) async throws -> Grid {
        try await page.reset(["view": ["screen": "grid"], "grid": ["speed": .number(speed)]], seenBy: driver)
        var looks: [Double] = [], clicks: [Double] = []
        let begun = ContinuousClock.now
        while begun.duration(to: .now) < duration {
            let a = ContinuousClock.now
            let seen = try await driver.observe(.elements)
            let b = ContinuousClock.now
            guard let spot = seen.elements.first(where: { $0.label == "Target" })?.frame?.center else { throw FixtureError("no target on the grid") }
            do { try await driver.perform(.click(.point(spot)), in: seen) } catch DriverError.targetChanged { continue }
            looks.append(a.duration(to: b).seconds)
            clicks.append(b.duration(to: .now).seconds)
        }
        let seconds = begun.duration(to: .now).seconds
        try await Task.sleep(for: .milliseconds(200))
        let grid = try await page.world().state["grid"]
        guard case .number(let hits) = grid["hits"], case .number(let misses) = grid["misses"], case .number(let sum) = grid["offSum"], case .number(let most) = grid["offMost"] else { throw FixtureError("the grid kept no score") }
        return Grid(mode: mode, seconds: seconds, hits: Int(hits), misses: Int(misses), hitRate: Rate(Int(hits), of: Int(hits + misses)),
                    clicksPerSecond: (hits + misses) / seconds, meanOffset: sum / hits, worstOffset: most,
                    look: Spread(looks), click: Spread(clicks))
    }
}
