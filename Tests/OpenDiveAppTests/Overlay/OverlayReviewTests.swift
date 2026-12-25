import AppKit
import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveApp

extension Live {
    /// What the review of P2-B found.
    @MainActor @Suite struct OverlayReviewTests {
        init() { _ = NSApplication.shared }

        private func x(of stage: StageApp) -> CGRect? {
            windowsOnScreen().first { $0.processID == stage.processID && $0.frame.size == CGSize(width: 22, height: 22) && $0.layer == 102 }?.frame
        }

        /// The person cleared nothing and left the pointer at a mark. The X beside it lies over the button the agent needs.
        @Test func theXIsNeverInTheAgentsWay() async throws {
            let app = try await ControlsApp(), stage = try await StageApp("idle")
            defer { app.stop(); stage.stop() }
            let target = try #require(app.frame(of: "Target")), corner = CGPoint(x: target.midX, y: target.midY + 26)
            Hand.move(to: CGPoint(x: 5, y: 500))
            stage.tell("mark box red \(corner.x - 105) \(corner.y + 5) 100 40")
            try await Task.sleep(for: .milliseconds(500))
            Hand.rest(at: corner)
            let place = try await eventually("the X") { x(of: stage) }
            try #require(place.contains(CGPoint(x: target.midX, y: target.midY)), "\(place) is not over \(target), so this proves nothing")
            try await Task.sleep(for: .milliseconds(500))
            // The driver may refuse, but it has to know what is there: asking macOS about our own window ends the app.
            stage.tell("try \(target.midX) \(target.midY)")
            let said = try await eventually("an answer") { stage.lines.first { $0.hasPrefix("tried: ") } }
            #expect(said.contains("covered by a window of"), "\(said)")
            #expect(app.pressed("Target") == 0 && !stage.lines.contains { $0.hasPrefix("command erase") })
            // And in a task it makes way.
            stage.tell("cursor \(target.midX) \(target.midY) press")
            try await eventually("no X where the agent works") { x(of: stage) == nil ? true : nil }
            stage.tell("try \(target.midX) \(target.midY)")
            try await eventually("the press") { app.pressed("Target") == 1 ? true : nil }
        }

        @Test func theXLeavesWithAMarkWithoutWords() async throws {
            let app = try await ControlsApp(), stage = try await StageApp("idle")
            defer { app.stop(); stage.stop() }
            let target = try #require(app.frame(of: "Target"))
            Hand.move(to: CGPoint(x: 5, y: 500))
            stage.tell("draw " + String(decoding: try JSONEncoder().encode(Drawing.mark(.box, at: .point(Point(x: target.midX, y: target.midY)), text: "")), as: UTF8.self))
            try await stage.wait(for: "drawn true")
            try await Task.sleep(for: .milliseconds(500))
            Hand.rest(at: CGPoint(x: target.maxX + 5, y: target.minY - 5))
            try await eventually("the X") { x(of: stage) }
            app.send("move 150 -90")
            try await eventually("no X at the old place", within: .seconds(4)) { x(of: stage) == nil ? true : nil }
        }
    }
}
