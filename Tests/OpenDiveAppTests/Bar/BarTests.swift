import AppKit
import ApplicationServices
import Carbon.HIToolbox
import OpenDiveCore
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveApp

extension Live {
    @Suite struct BarTests {
        /// From the key to the window on the screen, as the window server sees it. ⌃Space, over an ordinary app and over one that fills the screen.
        @Test(arguments: [false, true]) func opensAtOnceAndLeavesTheAppInFront(filled: Bool) async throws {
            let keyboard = await Keyboard(), stage = try await StageApp("idle")
            let other = filled ? nil : try await OtherApp(), film = filled ? try await StageApp("idle") : nil, front = other?.processID ?? film!.processID
            defer { stage.stop(); other?.stop(); film?.stop() }
            if let film {
                film.tell("cover")
                for _ in 0..<200 where focus().app != front || focus().element == nil {
                    NSRunningApplication(processIdentifier: front)?.activate() // macOS may refuse an app that asks for itself
                    try await Task.sleep(for: .milliseconds(25))
                }
                try #require(focus().app == front && focus().element != nil)
            }
            let before = focus(), number = kCGWindowOwnerPID as String
            func isShown() -> Bool {
                (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).contains { $0[number] as? pid_t == stage.processID && $0[kCGWindowLayer as String] as? Int == FloatingPanel.level.rawValue }
            }
            var times: [Double] = []
            for _ in 0..<30 {
                #expect(!isShown())
                let start = ContinuousClock.now
                Program.key(kVK_Space, .maskControl)
                while !isShown(), ContinuousClock.now - start < .seconds(2) { usleep(500) }
                times.append(milliseconds(ContinuousClock.now - start))
                try await Task.sleep(for: .milliseconds(60))
                #expect(focus().app == front && keyboardOwner() == stage.processID)
                Program.key(kVK_Space, .maskControl)
                for _ in 0..<200 where isShown() { try await Task.sleep(for: .milliseconds(5)) }
                try await Task.sleep(for: .milliseconds(60))
                #expect(keyboardOwner() == front)
            }
            print("METRIC bar_open_ms filled=\(filled) first=\(times[0]) p50=\(percentile(times, 0.5)) p95=\(percentile(times, 0.95)) max=\(times.max() ?? 0) n=\(times.count)")
            #expect(times.max() ?? 999 <= 100)
            #expect(before.app == front && before.element != nil && focus().element == before.element, "the focus is where it was")
            try await keyboard.restore()
        }

        @Test func theKeyboardComesAndGoesAndNothingElseMoves() async throws {
            let keyboard = await Keyboard(), stage = try await StageApp("working"), other = try await OtherApp()
            defer { stage.stop(); other.stop() }
            let before = focus()
            #expect(before.element != nil)
            func untouched(_ what: Comment, keyboard: pid_t) { let now = focus(); #expect(now.app == before.app && now.element == before.element && keyboardOwner() == keyboard, what) }

            // Seen, but not listening.
            var bar = try await stage.show("working").bar
            #expect(bar.isShown && !bar.hasKeyboard)
            untouched("it appeared by itself", keyboard: other.processID)
            // A press on a button leaves the keyboard alone. The first press counts.
            Program.click(try stage.center("Pause"))
            try await stage.waitForCommand("pause")
            untouched("after a click on Pause", keyboard: other.processID)
            Program.click(try stage.center("Stop"))
            try await stage.waitForCommand("stop")
            untouched("after a click on Stop", keyboard: other.processID)
            // Opened by a click: it takes the keyboard, and only that.
            bar = try await stage.show("idle").bar
            Program.click(CGPoint(x: bar.frame.minX + 200, y: bar.frame.minY + 30))
            try await Task.sleep(for: .milliseconds(150))
            untouched("after a click into the field", keyboard: stage.processID)
            Program.type("Sort my files")
            Program.key(kVK_Return)
            try await stage.waitForCommand("submit(\"Sort my files\")")
            try await Task.sleep(for: .milliseconds(100))
            untouched("after sending", keyboard: other.processID)
            // Escape.
            Program.key(kVK_Space, .maskControl)
            try await Task.sleep(for: .milliseconds(150))
            untouched("after the shortcut", keyboard: stage.processID)
            Program.key(kVK_Escape)
            try await Task.sleep(for: .milliseconds(150))
            untouched("after Escape", keyboard: other.processID)
            #expect(try await !stage.windows().bar.isShown)
            try await keyboard.restore()
        }

        /// The field changes its place with the state. Whoever is writing in it must not notice.
        @Test func aTextBeingWrittenOutlivesTheState() async throws {
            let stage = try await StageApp("working")
            defer { stage.stop() }
            try await stage.show("working", "write")
            Program.type("one ")
            for (state, word) in [("done", "two "), ("working", "three "), ("review", "four "), ("error", "five "), ("idle", "six")] {
                try await stage.show(state)
                #expect(try await stage.windows().bar.hasKeyboard, "\(state)")
                Program.type(word)
                try await Task.sleep(for: .milliseconds(100))
            }
            Program.key(kVK_Return)
            try await stage.waitForCommand("submit")
            #expect(stage.commands.last == "submit(\"one two three four five six\")")
        }

        /// F-03. Let go anywhere, it settles in the nearest place, and the place is kept.
        @Test func theBarIsDraggedToItsPlaces() async throws {
            let stage = try await StageApp("working"), other = try await OtherApp()
            defer { stage.stop(); other.stop() }
            let home = try await stage.show("working").bar.frame, top = home.minY
            for (x, expected) in [(100.0, 8.0), (1200, 1280 - 8 - home.width), (640, home.minX)] {
                let bar = try await stage.windows().bar.frame, from = CGPoint(x: bar.minX + 300, y: bar.minY + 12)
                Program.press(from, .leftMouseDown)
                for i in 1...20 { Program.press(CGPoint(x: from.x + (x - bar.midX) * Double(i) / 20, y: from.y + Double(i) * 10), .leftMouseDragged); usleep(8_000) }
                Program.press(CGPoint(x: from.x + x - bar.midX, y: from.y + 200), .leftMouseUp)
                let now = try await stage.show("working").bar.frame
                #expect(now.minX == expected && now.minY == top, "\(x): \(now)")
                #expect(focus().app == other.processID && keyboardOwner() == other.processID)
            }
            #expect(stage.commands == [])
        }

        /// Also the first one, and very short ones.
        @Test func everyPressCounts() async throws {
            let stage = try await StageApp("working"), other = try await OtherApp()
            defer { stage.stop(); other.stop() }
            try await stage.show("working")
            let p = try stage.center("Pause")
            for held in [0, 40] {
                let before = stage.commands.count
                for _ in 0..<20 {
                    Program.press(p, .leftMouseDown)
                    if held > 0 { try await Task.sleep(for: .milliseconds(held)) }
                    Program.press(p, .leftMouseUp)
                    try await Task.sleep(for: .milliseconds(100))
                }
                print("METRIC presses held=\(held) counted=\(stage.commands.count - before) of 20")
                #expect(stage.commands.count - before == 20, "held for \(held) ms")
            }
        }

        @Test func returnCorrectsAndCommandReturnQueues() async throws {
            let stage = try await StageApp("working"), other = try await OtherApp()
            defer { stage.stop(); other.stop() }
            try await stage.show("working", "write")
            Program.type("Make it shorter")
            Program.key(kVK_Return)
            try await stage.waitForCommand("submit(\"Make it shorter\")")
            try await stage.show("write")
            Program.type("Then print it")
            Program.key(kVK_Return, .maskCommand)
            try await stage.waitForCommand("enqueue(\"Then print it\")")
            #expect(!stage.commands.contains("resume"), "nothing had been paused")
            // The pause that opening the bar causes ends with what the person wanted to add.
            try await stage.show("write", "paused by the person")
            Program.type("And file it")
            Program.key(kVK_Return, .maskCommand)
            try await stage.waitForCommand("resume")
            // A longer one is the person's own.
            try await stage.show("paused by the person")
            try await Task.sleep(for: .milliseconds(1200))
            let count = stage.commands.count
            try await stage.show("write")
            Program.type("Later")
            Program.key(kVK_Return, .maskCommand)
            try await stage.waitForCommand("enqueue(\"Later\")", after: count)
            try await Task.sleep(for: .milliseconds(100))
            #expect(!stage.commands.dropFirst(count).contains("resume"))
        }

        @Test func commandDAsksOnceAndThenListens() async throws {
            let stage = try await StageApp("idle", "bar")
            defer { stage.stop() }
            try await stage.show("write")
            Program.key(kVK_ANSI_D, .maskCommand)
            try await Task.sleep(for: .milliseconds(200))
            try await stage.show("where")
            #expect(stage.elements.contains { $0.value.contains("The sound stays here") })
            #expect(!stage.commands.contains { $0.contains("voice") }, "not before they agree")
            Program.click(try stage.center("Allow Voice"))
            try await stage.waitForCommand("use(OpenDiveCore.SessionState.Input.voice)")
            // While it listens the same key goes back to typing.
            try await stage.show("listening")
            try await stage.show("write")
            Program.key(kVK_ANSI_D, .maskCommand)
            try await stage.waitForCommand("use(OpenDiveCore.SessionState.Input.typing)")
        }

        /// F-04 for VoiceOver: what an accessibility client hears for every state, and that a change is announced.
        @Test func voiceOverHearsEveryState() async throws {
            let stage = try await StageApp("idle", "bar")
            defer { stage.stop() }
            let heard = Announcements(of: stage.processID)
            try #require(heard.start())
            defer { heard.stop() }
            for (example, word) in [("listening", "Listening"), ("working", "Working"), ("paused on request", "Paused"), ("review", "Needs your OK"), ("error", "Something is wrong"), ("idle", "Ready"),
                                    ("done", "Done"), ("stalled", "Could not go on"), ("limit reached", "Stopped at a limit"), ("stopped", "Stopped")] {
                try await stage.show(example)
                #expect(stage.elements.contains { $0.label.hasPrefix(word) || $0.value.hasPrefix(word) }, "\(example): \(stage.elements.map { $0.label + "|" + $0.value })")
                #expect(heard.all.last?.hasPrefix(word) ?? false, "\(example) was announced as \(heard.all.last ?? "nothing")")
                let nameless = stage.elements.filter { ["AXButton", "AXMenuButton", "AXPopUpButton"].contains($0.role) && $0.label.isEmpty }
                #expect(nameless.isEmpty, "\(example): a button without a name")
            }
        }

        /// The driver will not act on what one of our windows covers, so it waits a moment for the bar, and the bar has to go.
        @Test func theBarLeavesTheTarget() async throws {
            let other = try await OtherApp(), stage = try await StageApp("working")
            defer { stage.stop(); other.stop() }
            let window = copy(AXUIElementCreateApplication(other.processID), "AXFocusedWindow") as! AXUIElement
            var corner = CGPoint(x: 0, y: 30), size = CGSize(width: 1280, height: 600)
            AXUIElementSetAttributeValue(window, "AXPosition" as CFString, AXValueCreate(.cgPoint, &corner)!)
            AXUIElementSetAttributeValue(window, "AXSize" as CFString, AXValueCreate(.cgSize, &size)!)
            let home = try await stage.show("working").bar.frame
            var times: [Double] = [], answers: [String] = []
            for i in 0..<40 {
                let now = try await stage.windows().bar.frame, p = CGPoint(x: now.midX, y: now.midY)
                #expect(owner(at: p) == stage.processID)
                if i < 20 {
                    let start = ContinuousClock.now
                    stage.tell("cursor \(p.x) \(p.y)")
                    while owner(at: p) == stage.processID, ContinuousClock.now - start < .seconds(1) { usleep(300) }
                    times.append(milliseconds(ContinuousClock.now - start))
                } else { answers.append(try await stage.ask("act \(p.x) \(p.y)", "tried")) }
            }
            print("METRIC bar_steps_aside_ms p50=\(percentile(times, 0.5)) max=\(times.max() ?? 0) n=\(times.count) clicks=\(answers.filter { $0 == "tried: done" }.count) of \(answers.count)")
            #expect(times.max() ?? 999 < 200)
            #expect(answers.allSatisfy { $0 == "tried: done" }, "\(answers)")
            #expect(try await stage.show("done", "working").bar.frame.origin == home.origin, "and it comes home")
        }

        /// Who chose never to be asked sees it for as long as a task runs, in both forms of the bar, and only then.
        @Test func notAskingIsAlwaysInSight() async throws {
            let stage = try await StageApp("working", "bar")
            defer { stage.stop() }
            func says() -> Bool { stage.elements.contains { ($0.label + $0.value).contains("Not asking before risky steps") } }
            try await stage.show("working")
            #expect(!says())
            for mode in ["light", "dark"] {
                try await stage.show(mode, "unasked on")
                #expect(says(), "\(mode)")
                try await stage.show("minimise")
                #expect(says(), "the small bar in \(mode)")
                try await stage.show("write")
            }
            try await stage.show("unasked off")
            #expect(!says(), "at once, in the middle of the task")
            try await stage.show("unasked on", "idle")
            #expect(!says(), "nothing runs")
        }

        /// The colours are the theme's own, and the choice in Settings changes every open window at once.
        @Test func everyOpenWindowFollowsTheChoice() async throws {
            let stage = try await StageApp("review", "bar")
            defer { stage.stop() }
            try await stage.show("photo", "place settings:general")
            try await stage.comeToTheFront()
            let window = try #require((copy(AXUIElementCreateApplication(stage.processID), "AXWindows") as? [AXUIElement])?.first { copy($0, "AXCloseButton") != nil })
            var p = CGPoint.zero, size = CGSize.zero
            AXValueGetValue(copy(window, "AXPosition") as! AXValue, .cgPoint, &p)
            AXValueGetValue(copy(window, "AXSize") as! AXValue, .cgSize, &size)
            let file = FileManager.default.temporaryDirectory.path + "/theme.png"
            for mode in [Theme.Mode.dark, .light, .dark] {
                let now = try await stage.show(mode.rawValue)
                try await Task.sleep(for: .milliseconds(500))
                let shoot = Process()
                (shoot.executableURL, shoot.arguments) = (URL(filePath: "/usr/sbin/screencapture"), ["-x", file])
                try shoot.run()
                shoot.waitUntilExit()
                let image = try #require(NSBitmapImageRep(data: Data(contentsOf: URL(filePath: file)))), scale = Double(image.pixelsWide) / Double(NSScreen.main?.frame.width ?? 1)
                for (what, at, wanted) in [("the bar", CGPoint(x: now.bar.frame.minX + 6, y: now.bar.frame.midY), Theme.color(.popover, mode)), ("the question", CGPoint(x: now.question.frame.minX + 6, y: now.question.frame.midY), Theme.color(.popover, mode)),
                                          ("settings", CGPoint(x: p.x + size.width - 30, y: p.y + size.height - 6), Pane.ground.color(mode)), ("its pages", CGPoint(x: p.x + 60, y: p.y + size.height - 20), Pane.side.color(mode))] {
                    // As it was drawn: turning it out of the profile of a virtual display adds an error of its own.
                    let c = try #require(image.colorAt(x: Int(at.x * scale), y: Int(at.y * scale)))
                    let off = max(abs(c.redComponent - wanted.r), abs(c.greenComponent - wanted.g), abs(c.blueComponent - wanted.b)) * 255
                    #expect(off <= 2, "\(what) in \(mode) is off by \(off): \(c)")
                }
            }
        }

        /// What the monitor and the driver are told about our windows follows them around.
        @Test func ourWindowsAreKnownWhereverTheyAre() async throws {
            let stage = try await StageApp("working")
            defer { stage.stop() }
            func isOurs(_ p: CGPoint) async throws -> Bool { try await stage.ask("ours \(p.x) \(p.y)", "ours") == "ours true" }
            let bar = try await stage.show("working").bar.frame, center = CGPoint(x: bar.midX, y: bar.midY)
            #expect(try await isOurs(center))
            let right = try await stage.show("right").bar.frame
            #expect(try await !isOurs(CGPoint(x: bar.minX + 20, y: bar.midY)))
            #expect(try await isOurs(CGPoint(x: right.midX, y: right.midY)))
            let question = try await stage.show("review").question.frame
            #expect(try await isOurs(CGPoint(x: question.midX, y: question.midY)))
            try await stage.show("idle", "place settings:general")
            try await stage.comeToTheFront()
            try await Task.sleep(for: .milliseconds(200))
            let window = try #require((copy(AXUIElementCreateApplication(stage.processID), "AXWindows") as? [AXUIElement])?.first { copy($0, "AXCloseButton") != nil })
            var p = CGPoint.zero
            AXValueGetValue(copy(window, "AXPosition") as! AXValue, .cgPoint, &p)
            let inside = CGPoint(x: p.x + 40, y: p.y + 60)
            #expect(try await isOurs(inside))
            let other = try await OtherApp(), above = copy(AXUIElementCreateApplication(other.processID), "AXFocusedWindow") as! AXUIElement
            defer { other.stop() }
            var corner = CGPoint(x: p.x - 10, y: p.y - 10)
            AXUIElementSetAttributeValue(above, "AXPosition" as CFString, AXValueCreate(.cgPoint, &corner)!)
            try await Task.sleep(for: .milliseconds(200))
            #expect(try await !isOurs(inside), "another window is in front of it")
            other.stop()
            try await Task.sleep(for: .milliseconds(200))
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            #expect(try await isOurs(inside), "at \(inside), ours is process \(stage.processID): \(list.prefix(14).map { "\($0["kCGWindowOwnerName"] ?? "?") \($0["kCGWindowOwnerPID"] ?? 0) layer \($0["kCGWindowLayer"] ?? 0) \(($0["kCGWindowBounds"] as? [String: Any])?.sorted { $0.key < $1.key }.map { "\($0.value)" } ?? [])" })")
            AXUIElementPerformAction(copy(window, "AXCloseButton") as! AXUIElement, "AXPress" as CFString)
            try await Task.sleep(for: .milliseconds(600))
            #expect(try await !isOurs(inside), "closed")
        }

        @Test func theAppQuitsAlthoughNobodyAsked() async throws {
            let process = Process()
            process.executableURL = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../.build/debug/OpenDiveLauncher").standardizedFileURL
            try process.run()
            defer { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
            try await Task.sleep(for: .seconds(2))
            let start = ContinuousClock.now
            #expect(NSRunningApplication(processIdentifier: process.processIdentifier)?.terminate() ?? false)
            while process.isRunning, ContinuousClock.now - start < .seconds(6) { try await Task.sleep(for: .milliseconds(10)) }
            print("METRIC quit_ms \(milliseconds(ContinuousClock.now - start))")
            #expect(!process.isRunning && process.terminationStatus == 0)
        }
    }
}

/// What VoiceOver would be told to say.
final class Announcements: Sendable {
    private struct State: @unchecked Sendable { var said: [String] = [], loop: CFRunLoop?, observer: AXObserver? }
    private let state = Mutex(State()), pid: pid_t
    init(of pid: pid_t) { self.pid = pid }
    var all: [String] { state.withLock { $0.said } }

    func start() -> Bool {
        var made: AXObserver?
        AXObserverCreateWithInfoCallback(pid, { _, _, _, info, me in
            guard let text = (info as NSDictionary)["AXAnnouncementKey"] as? String else { return }
            Unmanaged<Announcements>.fromOpaque(me!).takeUnretainedValue().state.withLock { $0.said.append(text) }
        }, &made)
        guard let made, AXObserverAddNotification(made, AXUIElementCreateApplication(pid), "AXAnnouncementRequested" as CFString, Unmanaged.passUnretained(self).toOpaque()) == .success else { return false }
        state.withLock { $0.observer = made }
        Thread { [self] in
            let source = state.withLock { s in s.loop = CFRunLoopGetCurrent(); return s.observer.map(AXObserverGetRunLoopSource) }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .defaultMode)
            CFRunLoopRun()
        }.start()
        return true
    }
    func stop() { state.withLock { $0.loop.map { CFRunLoopStop($0) } } }
}
