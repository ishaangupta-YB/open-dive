import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

extension Live { @Suite struct DisplayTests {
    struct Layout: Sendable, CustomTestStringConvertible {
        var width: Int, height: Int, retina: Bool, x: Int, y: Int, serial: Int
        var testDescription: String { "\(width)x\(height)\(retina ? "@2x" : "") at \(x),\(y)" }
    }

    /// A window of known place on a second display has to be found there, in the picture and by accessibility.
    @Test(arguments: [Layout(width: 1280, height: 800, retina: true, x: -1280, y: 0, serial: 1), Layout(width: 800, height: 1280, retina: false, x: 1024, y: -300, serial: 2),
                      Layout(width: 1280, height: 800, retina: false, x: 0, y: -800, serial: 3)])
    func everyDisplayMapsWithinOnePoint(layout: Layout) async throws {
        var display = VirtualDisplay(width: layout.width, height: layout.height, retina: layout.retina, serial: layout.serial)
        let id = try #require(display?.id)
        display?.move(x: Int32(layout.x), y: Int32(layout.y))
        try await Task.sleep(for: .milliseconds(700))
        let area = Rect<ScreenSpace>(CGDisplayBounds(id))
        let perception = Perception(excluded: []), fixture = FixtureApp()
        defer { fixture.stop() }
        var worst = 0.0, scale = 0.0
        for (dx, dy) in [(40.0, 60.0), (area.size.width - 260, area.size.height - 180)] {
            let wanted = Rect<ScreenSpace>(x: area.minX + dx, y: area.minY + dy, width: 200, height: 100)
            try await fixture.start("patch", [wanted.minX, wanted.minY, 200, 100].map { "\($0)" }, in: MacDesktop())
            for limits in [ImageLimits(maxLongEdge: 10_000, maxPixels: 1e9), .standard] {
                let s = try await perception.observe(.full(limits)), shot = try #require(s.screenshot, "\(s.notes)")
                #expect(shot.viewport.screen == area)
                #expect(s.elements.first?.frame == wanted, "accessibility says \(String(describing: s.elements.first?.frame))")
                let box = try #require(Pixels(shot)?.leak(aboveDock: false)), seen = shot.viewport.toScreen(box)
                scale = max(scale, shot.viewport.image.width / area.size.width)
                // Window corners are round, but every side has a straight part.
                worst = [worst, abs(seen.minX - wanted.minX), abs(seen.minY - wanted.minY), abs(seen.maxX - wanted.maxX), abs(seen.maxY - wanted.maxY)].max()!
            }
        }
        print("METRIC display_\(layout.testDescription.replacingOccurrences(of: " ", with: "_")) bounds=\(area.minX),\(area.minY),\(area.size.width)x\(area.size.height) scale=\(scale) worst_points=\(worst)")
        #expect(worst <= 1)
        if layout.retina { #expect(scale == 2, "the display is not 2x, so this proves nothing about Retina") }
        // The next test needs the machine as it was.
        fixture.stop()
        display = nil
        _ = try? await eventually("the display is gone", within: .seconds(2)) { WindowServer.displays().count == 1 ? true : nil }
        try await Task.sleep(for: .milliseconds(500))
    }

    /// Our points count from the top left, AppKit's from the bottom left.
    @Test func pointsCountFromTheTopLeft() async throws {
        let fixture = FixtureApp()
        defer { fixture.stop() }
        try await fixture.start("patch", ["100", "120", "200", "100"], in: MacDesktop())
        let hit = AXTree.live(at: Point(x: 110, y: 210)), miss = AXTree.live(at: Point(x: 110, y: 230))
        #expect(hit?.processID == fixture.processID)
        #expect(miss?.processID != fixture.processID)
        #expect(WindowServer.windows().contains { $0.processID == fixture.processID && $0.frame == Rect(x: 100, y: 120, width: 200, height: 100) })
    }
} }
