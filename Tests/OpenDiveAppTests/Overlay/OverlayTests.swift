import AppKit
import Foundation
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import OpenDiveTestKit
import Testing
@testable import OpenDiveApp

extension Live {
    @MainActor @Suite struct OverlayTests {
        /// An app that an earlier test started may still open its bar, over what is clicked here.
        init() { for window in NSApplication.shared.windows { window.orderOut(nil) } }

        static let mark = Mark(id: 1, shape: .box, text: "Here", frame: Rect(x: 300, y: 300, width: 200, height: 60))
        static func content(_ marks: [Mark] = [mark], cursor: CGPoint? = nil, step: Int = 0) -> OverlayContent {
            var c = OverlayContent()
            c.marks = marks
            c.cursor = cursor.map { .init(at: Point(x: $0.x, y: $0.y), step: step) }
            return c
        }

        // MARK: Out of the way

        /// The whole screen is covered by us, and still everything reaches the app below.
        @Test func clicksAndAccessibilityGoToTheAppBelow() async throws {
            let app = try await ControlsApp(), stage = try await StageApp("working"), overlay = Overlay { _ in }
            defer { app.stop(); stage.stop(); overlay.close() }
            overlay.show(Self.content())
            overlay.paintMagenta()
            let target = try #require(app.frame(of: "Target")), p = CGPoint(x: target.midX, y: target.midY)
            // The other process proves that this is not only so for the one that asks.
            stage.tell("mark circle red \(target.minX) \(target.minY) \(target.width) \(target.height) Press")
            stage.tell("mark box blue 0 30 1200 600 Everything")
            stage.tell("cursor \(p.x) \(p.y) press")
            for pid in [getpid(), stage.processID] {
                let ours = try await eventually("the panel of \(pid)") { windowsOnScreen().first { $0.processID == pid && $0.frame.size == CGDisplayBounds(CGMainDisplayID()).size } }
                #expect(ours.layer == 102 && windowsOnScreen().firstIndex { $0.id == ours.id }! < windowsOnScreen().firstIndex { $0.processID == app.processID }!, "it is not above the app, so this proves nothing")
            }
            for x in [target.minX + 5, target.midX, target.maxX - 5] {
                var hit: AXUIElement?, pid: pid_t = 0
                #expect(AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(x), Float(target.midY), &hit) == .success)
                AXUIElementGetPid(try #require(hit), &pid)
                #expect(pid == app.processID)
            }
            for n in 1...10 {
                Hand.click(at: p)
                try await eventually("press \(n)") { app.pressed("Target") == n ? true : nil }
            }
            // The driver looks at what covers a target before it clicks.
            let desktop = MacDesktop(), s = try await desktop.observe(.elements), button = try #require(s.elements.first { $0.label == "Target" })
            #expect(s.app.processID == app.processID)
            try await desktop.perform(.click(.point(try #require(button.frame).center)), in: s)
            try await eventually("the driver's press") { app.pressed("Target") == 11 ? true : nil }
            for panel in overlay.panels.values { #expect(!panel.canBecomeKey && !panel.canBecomeMain && !panel.isKeyWindow && panel.ignoresMouseEvents) }
            #expect(NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processID)
        }

        @Test func noPictureContainsIt() async throws {
            let app = try await ControlsApp(), seen = Overlay(sharing: .readOnly) { _ in }, overlay = Overlay { _ in }, desktop = MacDesktop()
            defer { app.stop(); seen.close(); overlay.close() }
            // Allowed in pictures, it fills them: so the pictures below would have shown it.
            seen.show(Self.content())
            seen.paintMagenta()
            let open = try await eventually("magenta on the screen") { let m = try await picture().magenta; return m > 0.9 ? m : nil }
            // Even so the driver leaves it out, because it is ours.
            var covered = 0.0
            func driver() async throws -> Double {
                let picture = try await eventually("a screenshot", within: .seconds(20)) { try await desktop.observe(.full()).screenshot.flatMap { NSBitmapImageRep(data: $0.data)?.cgImage }.map(Pixels.init) }
                covered = max(covered, picture.covered)
                return picture.magenta
            }
            let ours = try await driver()
            seen.close()
            try await eventually("it to be gone") { try await picture().magenta < 0.01 ? true : nil }

            overlay.show(Self.content())
            overlay.paintMagenta()
            try await Task.sleep(for: .milliseconds(700))
            var others = 0.0
            for _ in 0..<5 { others = max(others, try await picture().magenta); try await Task.sleep(for: .milliseconds(100)) }
            covered = 0 // the one that may be in pictures was covered, as it should be
            let normal = try await driver()
            print("METRIC overlay_in_pictures shared=\(open) shared_in_driver=\(ours) others=\(others) driver=\(normal)")
            #expect(ours < 0.001 && normal < 0.001)
            // It happened until 0.2.0: the overlay was left out, and then covered in grey like a private window, so the model saw nothing.
            #expect(covered < 0.05, "the model sees \(covered) of the screen in grey")
            #expect(others < 0.001, "another program's picture shows it")
        }

        /// With a space of its own, which only a real app gets.
        @Test func itIsAboveAFullScreenApp() async throws {
            let file = FileManager.default.temporaryDirectory.appending(path: "opendive-full.txt"), overlay = Overlay(sharing: .readOnly) { _ in }
            try "A page of text".write(to: file, atomically: true, encoding: .utf8)
            // Not started directly: macOS calls that a crash, in a box in the middle of the screen.
            let editor = try await NSWorkspace.shared.open([file], withApplicationAt: URL(filePath: "/System/Applications/TextEdit.app"), configuration: NSWorkspace.OpenConfiguration())
            defer { overlay.close(); editor.forceTerminate() }
            let window = try await eventually("a window") { () -> Window? in
                var v: CFTypeRef?
                return AXUIElementCopyAttributeValue(AXUIElementCreateApplication(editor.processIdentifier), "AXFocusedWindow" as CFString, &v) == .success ? v.map { Window(ref: $0 as! AXUIElement) } : nil
            }
            overlay.show(Self.content())
            overlay.paintMagenta()
            try await Task.sleep(for: .milliseconds(500))
            let screen = CGDisplayBounds(CGMainDisplayID())
            var asked = 0, last = ContinuousClock.now - .seconds(9)
            let list = try await eventually("a full screen", within: .seconds(15)) {
                // While TextEdit is still opening, it answers that it worked and stays as it is.
                if ContinuousClock.now - last > .seconds(3) {
                    #expect(AXUIElementSetAttributeValue(window.ref, "AXFullScreen" as CFString, true as CFBoolean) == .success)
                    (asked, last) = (asked + 1, .now)
                }
                let all = windowsOnScreen()
                return all.contains { $0.processID == editor.processIdentifier && $0.frame.width == screen.width && $0.frame.height > screen.height - 60 } ? all : nil
            }
            try await Task.sleep(for: .seconds(1.5)) // the spaces slide
            let share = try await eventually("the overlay above it") { let m = try await picture().magenta; return m > 0.9 ? m : nil }
            print("METRIC overlay_full_screen share=\(share) windows=\(list.count) asked=\(asked)")
        }
        private struct Window: @unchecked Sendable { let ref: AXUIElement } // an immutable reference

        @Test func aSecondDisplayGetsAPanelOfItsOwn() async throws {
            let overlay = Overlay(sharing: .readOnly) { _ in }
            defer { overlay.close() }
            overlay.show(Self.content())
            #expect(overlay.panels.count == 1)
            let second = try #require(VirtualDisplay(width: 1024, height: 768, retina: true))
            second.move(x: -1024, y: -200)
            let panel = try await eventually("a panel there") { overlay.panels[second.id].flatMap { p in windowsOnScreen().first { $0.id == CGWindowID(p.windowNumber) && $0.frame == CGDisplayBounds(second.id) }.map { _ in p.windowNumber } } }
            #expect(CGDisplayBounds(second.id).origin == CGPoint(x: -1024, y: -200) && panel > 0)
            // A mark at a negative place is drawn there, and only there.
            overlay.show(Self.content([Mark(id: 2, shape: .box, frame: Rect(x: -900, y: -100, width: 300, height: 200), color: .red)]))
            try await eventually("its left and lower edges on the second display") {
                let shot = try await picture(of: second.id) // one pixel for a point
                return shot.isRed(119, 200) && shot.isRed(270, 305) && !shot.isRed(119, 320) && !shot.isRed(270, 200) ? true : nil
            }
            // Two pixels for a point there, so words have to be drawn at that size.
            overlay.show(Self.content([Mark(id: 3, shape: .badge, text: "Sharp", frame: Rect(x: -900, y: -100, width: 300, height: 200))]))
            func sizes(_ l: CALayer) -> [Double] { (l is CATextLayer ? [Double(l.contentsScale)] : []) + (l.sublayers ?? []).flatMap(sizes) }
            // macOS shows it at the plain size first, and says so when it has changed its mind.
            try await eventually("sharp words") { overlay.panels[second.id].map { sizes($0.scene.root) } == [2] ? true : nil }
            // macOS keeps it until this process ends, so nobody here sees it go. Never mirror or remove displays by
            // other means: that restarted the window server, and with it the whole session.
        }

        /// Once nothing is shown there is not even a window.
        @Test func nothingIsLeftWhenThereIsNothingToShow() async throws {
            let overlay = Overlay { _ in }
            overlay.show(Self.content())
            #expect(overlay.panels.values.allSatisfy { $0.isVisible })
            overlay.show(OverlayContent())
            try await eventually("no window") { overlay.panels.values.allSatisfy { !$0.isVisible } ? true : nil }
        }

        // MARK: What the session says

        /// The part as the app makes it, on a scripted session.
        @Test func thePartFollowsTheSession() async throws {
            let engine = ScriptedSession(), app = AppContext(session: Session(engine), preferences: PreferenceStore(UserDefaults(suiteName: UUID().uuidString)!), keys: KeyStore())
            app.launch([OverlayPart.self])
            let part = try #require(app.parts[0] as? OverlayPart), overlay = try #require(part.overlay), card = try #require(part.card)
            defer { overlay.close(); card.panel.close() }
            /// The marks, and whether the card with the words is there.
            func shows(_ marks: [Mark.ID], words: Bool) -> Bool? { overlay.layout.items.map(\.id) == marks && card.panel.isThere == words ? true : nil }
            engine.change { $0.phase = .working; $0.label = "Reading"; $0.marks = [Self.mark]; $0.cursor = .init(at: Point(x: 500, y: 500)) }
            try await eventually("both") { shows([1], words: true) }
            let area = try #require(NSScreen.main?.visibleFrame)
            #expect(card.panel.frame.maxX > area.maxX - 30 && card.panel.frame.minY < area.minY + 30, "in the lower right corner")
            #expect(card.panel.ignoresMouseEvents, "the agent may click there")
            // It goes out of the way of what the agent does.
            engine.change { $0.cursor = .init(at: Point(x: card.panel.frame.midX, y: (NSScreen.screens[0].frame.maxY - card.panel.frame.midY))) }
            try await eventually("the other corner") { card.panel.frame.minX < area.minX + 30 ? true : nil }
            let question = try #require(SessionState.examples.first { $0.name == "review" }?.state.question)
            engine.change { $0.phase = .review; $0.question = question }
            try await eventually("our question alone") { shows([], words: false) }
            engine.change { $0.phase = .working; $0.question = nil }
            try await eventually("both again") { shows([1], words: true) }
            overlay.onClear(1)
            card.onClose()
            try await eventually("the command") { engine.commands == [.erase(1)] ? true : nil }
            #expect(shows([1], words: false) == true, "clearing the reply is nobody else's business")
            engine.change { $0.reply.grow("Hello") }
            engine.change { $0.marks = [] }
            try await eventually("nothing") { shows([], words: false) }
            func end(_ answer: String) { engine.change { $0.phase = .idle; $0.reply = Reply(answer: answer); $0.ending = .completed(answer) } }
            func begin() { engine.change { $0.phase = .working; $0.reply = Reply(); $0.ending = nil } }
            end("Hello again")
            try await Task.sleep(for: .milliseconds(200))
            begin()
            try await eventually("the next task") { shows([], words: true) }
            end("Next")
            try await eventually("a short word to leave by itself", within: .seconds(9)) { shows([], words: false) }
            begin()
            end("One.\n\nTwo.")
            try await eventually("an answer") { shows([], words: true) }
            try await Task.sleep(for: .seconds(6))
            #expect(shows([], words: true) == true, "an answer waits for whoever reads it")
            // They want no card at all.
            app.preferences.value.replyPlace = .hidden
            try await Task.sleep(for: .milliseconds(300))
            #expect(!card.panel.isThere)
        }

        @Test func nothingTravelsWithReducedMotion() throws {
            for isStill in [false, true] {
                let overlay = Overlay(reducesMotion: { isStill }) { _ in }
                defer { overlay.close() }
                var moved = Self.mark
                moved.frame?.origin.x += 80
                overlay.show(Self.content(cursor: CGPoint(x: 100, y: 100)))
                overlay.show(Self.content([moved], cursor: CGPoint(x: 500, y: 400), step: 1))
                let scene = try #require(overlay.panels[CGMainDisplayID()]).scene
                var keys: Set<String> = []
                func collect(_ layer: CALayer) { keys.formUnion(layer.animationKeys() ?? []); for part in layer.sublayers ?? [] { collect(part) } }
                collect(scene.root)
                #expect(keys.isDisjoint(with: ["go", "glide", "draw", "press.transform.scale"]) == isStill, "\(keys)")
            }
        }

        /// Words arrive many times a second.
        @Test func aGrowingReplyCostsLittle() {
            let overlay = Overlay { _ in }, words = (0..<300).map { "word\($0)" }
            defer { overlay.close() }
            var content = Self.content(cursor: CGPoint(x: 600, y: 500))
            let start = ContinuousClock.now
            for n in 1...300 {
                content.reply = .init(text: words[..<n].joined(separator: " "), color: .blue)
                overlay.show(content)
            }
            let each = (ContinuousClock.now - start) / 300
            print("METRIC reply_update=\(each)")
            #expect(each < .milliseconds(8))
        }

        // MARK: Clearing

        @Test func theXAppearsBesideAPointerThatRestsAndOnlyThen() async throws {
            let app = try await ControlsApp(), stage = try await StageApp("idle")
            defer { app.stop(); stage.stop() }
            stage.tell("alone") // the bar would be in the way
            let target = try #require(app.frame(of: "Target")), corner = CGPoint(x: target.maxX + 5, y: target.minY - 5)
            let button = { windowsOnScreen().first { $0.processID == stage.processID && $0.frame.size == CGSize(width: 22, height: 22) && $0.layer == 102 }?.frame }
            Hand.move(to: CGPoint(x: 5, y: 500))
            stage.tell("mark box red \(target.minX) \(target.minY) \(target.width) \(target.height)")
            try await Task.sleep(for: .milliseconds(500))

            // Someone who goes for the button never meets it, however long they wait.
            Hand.rest(at: CGPoint(x: target.midX, y: target.midY))
            try await Task.sleep(for: .milliseconds(700))
            #expect(button() == nil)
            Hand.click(at: CGPoint(x: target.midX, y: target.midY))
            try await eventually("the press") { app.pressed("Target") == 1 ? true : nil }

            // At the corner it comes, but not under the pointer, and a click right away still goes through.
            Hand.rest(at: corner)
            let place = try await eventually("the X") { button() }
            #expect(!place.contains(corner) && !place.intersects(target))
            let below = app.log.count
            Hand.click(at: CGPoint(x: place.midX, y: place.midY))
            try await Task.sleep(for: .milliseconds(100))
            #expect(!stage.lines.contains { $0.hasPrefix("command erase") }, "a click in the first moment was not meant for the X")
            print("METRIC early_click reached_app=\(app.log.count > below)")

            // Away and it goes.
            Hand.move(to: CGPoint(x: 5, y: 500))
            try await eventually("no X") { button() == nil ? true : nil }

            Hand.rest(at: corner)
            let again = try await eventually("the X again") { button() }
            try await Task.sleep(for: .milliseconds(400))
            Hand.move(to: CGPoint(x: again.midX + 3, y: again.midY))
            Hand.click(at: CGPoint(x: again.midX, y: again.midY))
            try await stage.wait(for: "command erase(Optional(1))")
            try await eventually("no X after it") { button() == nil ? true : nil }
            #expect(NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processID, "clearing took the focus")
        }

        // MARK: Moving

        /// Through the driver and the tracker, as in the app: a look four times a second.
        @Test func aMarkFollowsAWindow() async throws {
            let app = try await ControlsApp(), overlay = Overlay { _ in }, desktop = MacDesktop()
            defer { app.stop(); overlay.close() }
            var tracker = MarkTracker(), delays: [Double] = [], slowest = Duration.zero, lost = 0
            let first = try await desktop.observe(.elements), target = try #require(first.elements.first { $0.label == "Target" })
            tracker.draw(.mark(.circle, at: .element(target.id), text: "Here"), on: first)
            overlay.show(Self.content(tracker.marks))
            let scene = try #require(overlay.panels[CGMainDisplayID()]).scene, clock = ContinuousClock()
            for i in 0..<60 {
                try await Task.sleep(for: .milliseconds(Int.random(in: 250...500)))
                let goal = CGPoint(x: target.frame!.minX + Double(i % 5) * 40 + 7, y: target.frame!.minY + Double(i % 3) * 30 + 5), start = clock.now
                app.send("move \(Double(i % 5) * 40 + 7) \(-Double(i % 3) * 30 - 5)")
                var nextLook = clock.now + .milliseconds(Int.random(in: 0...250)) // wherever the clock happens to be
                while clock.now < start + .seconds(3) {
                    if clock.now >= nextLook {
                        nextLook = clock.now + .milliseconds(250)
                        let asked = clock.now
                        tracker.look(try await desktop.observe(.elements))
                        slowest = max(slowest, clock.now - asked)
                        if tracker.marks.isEmpty { lost += 1 }
                        overlay.show(Self.content(tracker.marks))
                    }
                    if let at = scene.layer(of: 1)?.presentation()?.position, hypot(at.x - goal.x, at.y - goal.y) < 2 { break }
                    try await Task.sleep(for: .milliseconds(5))
                }
                delays.append(Double((clock.now - start).components.attoseconds) / 1e15 + Double((clock.now - start).components.seconds) * 1_000)
            }
            let sorted = delays.sorted()
            print("METRIC follow_ms median=\(Int(sorted[30])) p95=\(Int(sorted[57])) worst=\(Int(sorted[59])) all=\(delays.map { Int($0) }) slowest_look=\(slowest) lost=\(lost) looks_every=250 glide=\(OverlayScene.glide)")
            #expect(sorted[59] < 700)
            app.send("swap")
            try await eventually("the mark to go with its button") {
                tracker.look(try await desktop.observe(.elements))
                overlay.show(Self.content(tracker.marks))
                return scene.layer(of: 1) == nil ? true : nil
            }
        }

        /// What is really on its way to the screen, asked once for every refresh.
        @Test func movementIsSmooth() async throws {
            let overlay = Overlay { _ in }
            defer { overlay.close() }
            overlay.show(Self.content(cursor: CGPoint(x: 100, y: 100)))
            try await Task.sleep(for: .milliseconds(500))
            let panel = try #require(overlay.panels[CGMainDisplayID()]), watch = Frames(panel.scene), link = try #require(panel.contentView).displayLink(target: watch, selector: #selector(Frames.tick))
            link.add(to: .main, forMode: .common)
            for i in 1...30 {
                var mark = Self.mark
                mark.frame = Rect(x: 300 + Double(i * 17 % 200), y: 300 + Double(i * 31 % 150), width: 200, height: 60)
                overlay.show(Self.content([mark], cursor: CGPoint(x: i % 2 == 0 ? 150 : 1_100, y: 100 + Double(i * 53 % 500)), step: i))
                try await Task.sleep(for: .milliseconds(200))
            }
            link.invalidate()
            let gaps = zip(watch.times, watch.times.dropFirst()).map { ($1 - $0) * 1_000 }.sorted()
            let still = zip(watch.places, watch.places.dropFirst()).count { $0 == $1 }
            print("METRIC frames=\(gaps.count) median=\(gaps[gaps.count / 2]) p95=\(gaps[gaps.count * 95 / 100]) p99=\(gaps[gaps.count * 99 / 100]) worst=\(gaps.last!) over_20ms=\(gaps.count { $0 > 20 }) same_place_twice=\(still) refresh=\(NSScreen.main?.maximumFramesPerSecond ?? 0) gpu=\(MTLCreateSystemDefaultDevice()?.name ?? "none")")
            #expect(gaps.count > 200 && gaps[gaps.count / 2] < 17.5)
        }

        /// Sent elsewhere halfway, pressed again too early, told to wait: whatever happens, it goes on from how it looks.
        @Test func nothingOfThePointerJumps() async throws {
            let overlay = Overlay { _ in }
            defer { overlay.close() }
            let panel = try #require(overlay.panels[CGMainDisplayID()]), looks = Looks(panel.scene.cursor)
            let link = try #require(panel.contentView).displayLink(target: looks, selector: #selector(Looks.tick))
            overlay.show(Self.content(cursor: CGPoint(x: 100, y: 100)))
            try await Task.sleep(for: .milliseconds(900))
            link.add(to: .main, forMode: .common)
            var content = Self.content()
            for i in 0..<24 {
                let gesture = [SessionState.Cursor.Gesture.press, .press, .move, .type, .press, .scroll][i % 6], far = i % 4 == 0
                content.cursor = .init(at: Point(x: far ? 1_000 - Double(i) * 20 : 300 + Double(i % 3) * 6, y: 150 + Double(i % 5) * 90), gesture: gesture, step: i + 1)
                content.isWaiting = i % 7 == 6
                overlay.show(content)
                try await Task.sleep(for: .milliseconds([90, 170, 260, 430][i % 4]))
            }
            link.invalidate()
            let jumps = zip(looks.all, looks.all.dropFirst()).filter { $1.time - $0.time < 0.02 } // a frame that was missed is no jump
            /// Change in a sixtieth of a second.
            func worst(_ of: (Looks.Look) -> Double) -> Double { jumps.map { abs(of($1) - of($0)) / max(($1.time - $0.time) * 60, 1) }.max() ?? 9 }
            print("METRIC pointer_jumps n=\(jumps.count) halo=\(worst(\.halo)) size=\(worst(\.size)) lean=\(worst(\.lean))")
            #expect(jumps.count > 200 && worst(\.halo) < 0.1 && worst(\.size) < 0.09 && worst(\.lean) < 0.09)
        }

        @MainActor final class Looks: NSObject {
            struct Look { var time: Double, halo: Double, size: Double, lean: Double }
            var all: [Look] = []
            private let cursor: AgentCursor
            init(_ cursor: AgentCursor) { self.cursor = cursor }
            @objc func tick(_ link: CADisplayLink) {
                guard let arrow = cursor.arrow.presentation(), let halo = cursor.halo.presentation() else { return }
                // How it looks now, and not when this refresh was due: a callback may come late.
                all.append(Look(time: CACurrentMediaTime(), halo: Double(halo.opacity), size: arrow.value(forKeyPath: "transform.scale.x") as? Double ?? 1, lean: arrow.value(forKeyPath: "transform.rotation.z") as? Double ?? 0))
            }
        }

        @MainActor final class Frames: NSObject {
            var times: [Double] = [], places: [CGPoint] = []
            private let scene: OverlayScene
            init(_ scene: OverlayScene) { self.scene = scene }
            @objc func tick(_ link: CADisplayLink) {
                times.append(link.timestamp)
                if let p = scene.cursor.layer.presentation()?.position { places.append(p) }
            }
        }

        // MARK: Rest

        /// In a process of its own, since this one is busy testing. Nothing, then marks of every kind, then a cursor that has arrived.
        @Test func nothingRunsWhileNothingMoves() async throws {
            let stage = try await StageApp("idle"), seconds = ProcessInfo.processInfo.environment["CONTROL_FULL"] == "1" ? 20.0 : 5
            defer { stage.stop() }
            stage.tell("alone") // the bar has a life of its own while a task runs
            Hand.move(to: CGPoint(x: 5, y: 500))
            for (name, lines) in [("nothing", []), ("marks", Mark.Shape.allCases.filter { $0 != .line }.enumerated().map { "mark \($1.rawValue) blue \(100 + $0 * 130) 300 80 24 Words here" } + ["reply Here is what I found on this page"]), ("cursor", ["cursor 600 500 type"])] {
                for line in lines { stage.tell(line) }
                try await Task.sleep(for: .seconds(2.5))
                let before = Self.cpu(of: stage.processID), start = ContinuousClock.now
                try await Task.sleep(for: .seconds(seconds))
                let share = (Self.cpu(of: stage.processID) - before) / seconds * 100
                print("METRIC idle_cpu \(name)=\(share)% over \(ContinuousClock.now - start)")
                #expect(share < 1, "\(name)")
            }
        }

        /// Seconds of processor time so far.
        static func cpu(of pid: pid_t) -> Double {
            var info = rusage_info_v4()
            let error = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
            var base = mach_timebase_info()
            mach_timebase_info(&base)
            return error == 0 ? Double(info.ri_user_time + info.ri_system_time) * Double(base.numer) / Double(base.denom) / 1e9 : .infinity
        }
    }
}
