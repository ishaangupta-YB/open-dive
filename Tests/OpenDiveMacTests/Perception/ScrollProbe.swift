import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import Testing

extension Live { @Suite struct ScrollProbe {
    /// After a scroll: when does the picture stop changing, and when do the positions?
    @Test func lagAfterScrolling() async throws {
        let page = try loginPage(), perception = Perception(excluded: [])
        for (name, start) in [("safari", TestApp.safari), ("chrome", TestApp.chrome)] {
            let app = try start(page)
            defer { app.stop(); if name == "safari" { quit("com.apple.Safari") } }
            let s = try await eventually("the page in \(name)", within: .seconds(40)) { () async throws -> Snapshot? in
                let s = try await perception.observe(.elements)
                return s.elements.contains { $0.label == "Link here" } && s.app.windowTitle.contains("Login page") ? s : nil
            }
            try await Task.sleep(for: .seconds(1))
            let link = try await perception.handle(try #require(s.elements.first { $0.label == "Link here" }).id).ref
            let window = try #require(s.elements.first?.frame), display = Rect<ScreenSpace>(CGDisplayBounds(CGMainDisplayID()))
            for (round, amount) in [-120, 120, -400, 400, -40, 40].enumerated() {
                _ = try await perception.observe(.full())
                CGWarpMouseCursorPosition(CGPoint(x: window.center.x, y: window.center.y + 100))
                let begun = Moment.now, first = AXTree.frame(of: link)
                CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(amount), wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
                var last = first, moves: [(Double, Double)] = [], reads: [Double] = []
                while Moment.now < begun + 1_300 {
                    let asked = Moment.now, now = AXTree.frame(of: link)
                    reads.append(Double(Moment.now.nanoseconds - asked.nanoseconds) / 1e6)
                    if now != last { moves.append((Double(Moment.now.nanoseconds - begun.nanoseconds) / 1e6, now?.minY ?? -1)); last = now }
                    try await Task.sleep(for: .milliseconds(8))
                }
                let frame = try await perception.capture.frame(of: CGMainDisplayID(), area: display, limits: nil, hiding: [], windows: [], after: .now)
                let drawn = frame.changes.filter { $0.at > begun && ($0.area.intersection(window).map { $0.size.width * $0.size.height } ?? 0) > 20_000 }.map { Double($0.at.nanoseconds - begun.nanoseconds) / 1e6 }
                print("METRIC scroll_\(name)_\(round) by=\(amount) pixels_first=\(Int(drawn.first ?? -1)) pixels_last=\(Int(drawn.last ?? -1)) frames=\(drawn.count) moves=\(moves.prefix(3).map { "\(Int($0.0))ms:\($0.1)" })..\(moves.suffix(2).map { "\(Int($0.0))ms:\($0.1)" }) n=\(moves.count) from=\(first?.minY ?? -1) read_max=\(reads.max()!)")
            }
        }
    }
} }
