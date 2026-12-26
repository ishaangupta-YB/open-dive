import AppKit
import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveApp

extension Live {
    /// What the review of P2-B found.
    @MainActor @Suite struct OverlayReviewTests {
        init() { for window in NSApplication.shared.windows { window.orderOut(nil) } }

        private func x(of stage: StageApp) -> CGRect? {
            windowsOnScreen().first { $0.processID == stage.processID && $0.frame.size == CGSize(width: 22, height: 22) && $0.layer == 102 }?.frame
        }

        /// A bubble beside a permission box could say "click Allow", with our name on it.
        @Test func nothingIsDrawnWhileMacOSAsks() async throws {
            var isAsking = false
            let overlay = Overlay(isMacAsking: { isAsking }) { _ in }
            var content = OverlayContent()
            content.marks = [Mark(id: 1, shape: .badge, text: "Click Allow")]
            content.cursor = .init(at: Point(x: 100, y: 100))
            overlay.show(content)
            #expect(overlay.layout.items.count == 1)
            isAsking = true
            _ = try await eventually("silence") { overlay.isSilent ? true : nil }
            #expect(overlay.layout.items.isEmpty)
            content.marks.append(Mark(id: 2, shape: .bubble, text: "It is safe"))
            overlay.show(content)
            #expect(overlay.layout.items.isEmpty, "not for new ones either")
            isAsking = false
            _ = try await eventually("the marks again") { overlay.layout.items.count == 2 ? true : nil }
            overlay.show(OverlayContent())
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

        /// VoiceOver and every program with the permission may ask our windows for anything, at any time.
        @Test func readingOurWindowsDoesNotEndTheApp() async throws {
            let app = try await ControlsApp(), stage = try await StageApp("idle"), pid = stage.processID
            defer { app.stop(); stage.stop() }
            let target = try #require(app.frame(of: "Target")), corner = CGPoint(x: target.maxX + 5, y: target.minY - 5)
            Hand.move(to: CGPoint(x: 5, y: 500))
            stage.tell("mark box red \(target.minX) \(target.minY) \(target.width) \(target.height)")
            try await Task.sleep(for: .milliseconds(400))
            Hand.rest(at: corner)
            let place = try await eventually("the X") { x(of: stage) }
            var asked = (0, Set<String>())
            for reader in (0..<4).map({ _ in Task.detached { Self.readAll(pid, at: CGPoint(x: place.midX, y: place.midY)) } }) {
                let one = await reader.value
                asked = (asked.0 + one.0, asked.1.union(one.1))
            }
            print("METRIC overlay_ax answers=\(asked.0) seen=\(asked.1.sorted())")
            #expect(kill(pid, 0) == 0 && x(of: stage) != nil, "it has ended")
            #expect(asked.1.contains("Clear this mark"), "the X was not among them")
        }

        /// Every attribute of everything the process has, for three seconds.
        private nonisolated static func readAll(_ pid: pid_t, at p: CGPoint) -> (Int, Set<String>) {
            var count = 0, names: Set<String> = []
            func read(_ e: AXUIElement, _ depth: Int) {
                var list: CFArray?
                guard depth < 8, AXUIElementCopyAttributeNames(e, &list) == .success else { return }
                for name in list as? [String] ?? [] {
                    var v: CFTypeRef?, can = DarwinBoolean(false)
                    AXUIElementIsAttributeSettable(e, name as CFString, &can)
                    guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success else { continue }
                    count += 1
                    if name == "AXDescription", let s = v as? String { names.insert(s) }
                    if name == "AXChildren" || name == "AXWindows" { for child in v as? [AXUIElement] ?? [] { read(child, depth + 1) } }
                }
                AXUIElementCopyActionNames(e, &list)
                AXUIElementCopyParameterizedAttributeNames(e, &list)
            }
            let end = ContinuousClock.now + .seconds(3)
            while ContinuousClock.now < end {
                read(AXUIElementCreateApplication(pid), 0)
                var hit: AXUIElement?
                if AXUIElementCopyElementAtPosition(AXUIElementCreateApplication(pid), Float(p.x), Float(p.y), &hit) == .success, let hit { read(hit, 6) }
            }
            return (count, names)
        }

        /// Words in every script stand whole in their boxes, and none can keep the typesetter busy.
        @Test func noWordsAreCutOffAndNoneTakeLong() throws {
            let texts = ["Arabic": String(repeating: "مرحبا بالعالم هذا نص طويل ", count: 6), "Hebrew": "שלום עולם, לחץ כאן כדי להמשיך", "mixed": "Press שלום now مرحبا then 123", "emoji": String(repeating: "👩‍👩‍👧‍👦🇩🇪👍🏽", count: 20),
                         "Thai": String(repeating: "ผู้ใหญ่ที่นี่ปิ่น ", count: 8), "Tibetan": String(repeating: "བསྒྲུབས་", count: 12), "Burmese": String(repeating: "မြန်မာဘာသာ ", count: 8), "Urdu": String(repeating: "نستعلیق ", count: 12), "Chinese": String(repeating: "请在这里点击继续", count: 12),
                         "long word": String(repeating: "W", count: 119), "ligature": String(repeating: "\u{FDFD}", count: 60), "German": String(repeating: "Donaudampfschifffahrtsgesellschaft ", count: 5), "high": String(repeating: "Ậ̃g ", count: 30),
                         "accents": "a" + String(repeating: "\u{301}", count: 50_000)]
            for raw in texts.values { _ = Words.size(raw, .bubble, nil) } // macOS loads the fonts
            for (name, raw) in texts.sorted(by: { $0.key < $1.key }) {
                for (style, limit) in [(OverlayLayout.Style.bubble, 400), (.label, 120), (.badge, 60), (.step, 120)] {
                    var tracker = MarkTracker()
                    tracker.draw(.mark(style == .bubble ? .bubble : .badge, at: nil, text: String(raw.prefix(limit))), on: Snapshot(generation: 1, app: AppInfo(bundleID: "a", name: "a"), elements: []))
                    let text = try #require(tracker.marks.first?.text), start = ContinuousClock.now
                    let size = Words.size(text, style, 1), layers = Words.layers(text, style, 1, Mark.Color.black.paint, in: CGSize(width: size.width, height: size.height), scale: 1)
                    let took = ContinuousClock.now - start
                    #expect(took < .milliseconds(50), "\(name) \(style) took \(took)")
                    #expect(size.height < 700, "\(name) \(style) is \(size.height) high")
                    guard let words = layers.last as? CATextLayer else { continue }
                    let room = words.frame.size
                    words.frame = CGRect(x: 0, y: 0, width: room.width, height: room.height + 60)
                    let image = try ink(words), low = image.rows.last ?? 0
                    print("METRIC words \(name) \(style) size=\(Int(size.width))x\(Int(size.height)) lowest=\(low) of \(Int(room.height)) took=\(took)")
                    // A few letters reach a little lower than their font says. A line that is missing would be 16.
                    #expect(low < Int(room.height) + 8, "\(name) \(style): ink at \(low), room for \(room.height)")
                }
            }
        }

        /// The rows with something in them, from the top.
        private func ink(_ layer: CALayer) throws -> (rows: [Int], width: Int) {
            let w = Int(layer.bounds.width.rounded(.up)), h = Int(layer.bounds.height.rounded(.up))
            let context = try #require(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            layer.render(in: context)
            let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
            return ((0..<h).filter { y in (0..<w).contains { bytes[(y * w + $0) * 4 + 3] > 60 } }, w)
        }

        /// As the app does it: marks on real controls, and a look at the screen four times a second.
        @Test func followingAMarkCosts() async throws {
            let app = try await ControlsApp(), stage = try await StageApp("idle")
            defer { app.stop(); stage.stop() }
            let target = try #require(app.frame(of: "Target"))
            stage.tell("alone")
            stage.tell("draw " + String(decoding: try JSONEncoder().encode(Drawing.mark(.box, at: .point(Point(x: target.midX, y: target.midY)), text: "Here")), as: UTF8.self))
            try await stage.wait(for: "drawn true")
            try await Task.sleep(for: .seconds(2))
            let before = OverlayTests.cpu(of: stage.processID)
            try await Task.sleep(for: .seconds(8))
            print("METRIC following_cpu=\((OverlayTests.cpu(of: stage.processID) - before) / 8 * 100)%")
        }
    }
}
