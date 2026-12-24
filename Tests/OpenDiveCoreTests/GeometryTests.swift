import Testing
@testable import OpenDiveCore

@Suite struct GeometryTests {
    // A display left of the primary one has negative coordinates; Retina doubles the pixels.
    static let viewports: [Viewport] = [
        Viewport(screen: Rect(x: 0, y: 0, width: 1512, height: 982), image: Size(width: 1280, height: 831))!,
        Viewport(screen: Rect(x: -2560, y: -300, width: 2560, height: 1440), image: Size(width: 1568, height: 882))!,
        Viewport(screen: Rect(x: 1512, y: 120, width: 1080, height: 1920), image: Size(width: 720, height: 1280))!,
        Viewport(screen: Rect(x: 0, y: 0, width: 1, height: 1), image: Size(width: 3024, height: 1964))!,
    ]

    @Test(arguments: viewports) func roundTripIsLossless(v: Viewport) {
        var rng = SplitMix(seed: 7)
        for _ in 0..<2_000 {
            let p = Point<ScreenSpace>(x: v.screen.minX + rng.unit() * v.screen.size.width,
                                       y: v.screen.minY + rng.unit() * v.screen.size.height)
            let q = v.toScreen(v.toImage(p))
            #expect(abs(p.x - q.x) < 1e-6 && abs(p.y - q.y) < 1e-6)
        }
    }

    @Test(arguments: viewports) func everyValidModelPointStaysOnItsDisplay(v: Viewport) throws {
        for convention in [CoordinateConvention.imagePixels, .normalized(max: 1000), .normalized(max: 1)] {
            let (w, h) = switch convention {
            case .imagePixels: (v.image.width, v.image.height)
            case .normalized(let m): (m, m)
            }
            for fx in [0, 0.25, 0.5, 1] {
                for fy in [0, 0.25, 0.5, 1] {
                    let p = try v.resolve(x: w * fx, y: h * fy, convention: convention)
                    #expect(v.screen.contains(p), "\(convention) \(fx),\(fy) gave \(p)")
                }
            }
        }
    }

    @Test func impossiblePointsAreRejectedNotClamped() {
        let v = Self.viewports[0]
        #expect(throws: CoordinateError.self) { try v.resolve(x: 5000, y: 10, convention: .imagePixels) }
        #expect(throws: CoordinateError.self) { try v.resolve(x: -1, y: 10, convention: .imagePixels) }
        #expect(throws: CoordinateError.notFinite) { try v.resolve(x: .nan, y: 10, convention: .imagePixels) }
        #expect(throws: CoordinateError.self) { try v.resolve(x: 1001, y: 0, convention: .normalized(max: 1000)) }
    }

    @Test func emptyViewportCannotExist() {
        #expect(Viewport(screen: Rect(x: 0, y: 0, width: 0, height: 10), image: Size(width: 1, height: 1)) == nil)
    }

    @Test func fittingNeverEnlargesAndKeepsAspect() {
        let small = Viewport.fittedImageSize(for: Size(width: 800, height: 600), maxLongEdge: 1568, maxPixels: 2e6)
        #expect(small == Size(width: 800, height: 600))
        let big = Viewport.fittedImageSize(for: Size(width: 3024, height: 1964), maxLongEdge: 1568, maxPixels: 1_150_000)
        #expect(big.width <= 1568 && big.width * big.height <= 1_150_000)
        #expect(abs(big.width / big.height - 3024.0 / 1964.0) < 0.005)
    }
}

/// Seeded so a failure can be replayed.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double.random(in: 0..<1, using: &self) }
}
