import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

extension Live { @Suite struct ExclusionTests {
    /// True when everything a window shows is the gray that stands for "hidden" in `shot`.
    func isBlotted(_ window: ScreenWindow, in shot: Screenshot, inset: Double = 20) throws -> Bool {
        let image = try #require(Pixels(shot)), area = shot.viewport.toImage(window.frame).insetBy(dx: inset, dy: inset)
        for i in 0...20 {
            for j in 0...20 {
                let c = image.color(Int(area.minX + area.width * Double(i) / 20), Int(area.minY + area.height * Double(j) / 20))
                if abs(c.r - 128) > 12 || abs(c.g - 128) > 12 || abs(c.b - 128) > 12 { return false }
            }
        }
        return true
    }

    func window(of pid: pid_t) async throws -> ScreenWindow {
        try await eventually("a window of \(pid)") { WindowServer.windows().first { $0.processID == pid && (0...8).contains($0.layer) && $0.frame.size.width > 100 } }
    }

    /// The whole point: an excluded app is in nobody's picture, in front or behind.
    @Test(arguments: ["/System/Library/CoreServices/Applications/Keychain Access.app", "/System/Applications/Passwords.app", "/System/Applications/Calculator.app"])
    func excludedAppsAreNeitherReadNorShown(path: String) async throws {
        let perception = Perception(excluded: ["com.apple.calculator"]), fixture = FixtureApp()
        let app = try await openApp(path)
        defer { app.forceTerminate(); fixture.stop() }
        let secret = try await window(of: app.processIdentifier)
        // The runner may put a question in front of the app; then that is what must not be readable.
        let front = try await perception.observe(.full())
        if front.app.processID == app.processIdentifier { #expect(front.elements.isEmpty && front.screenshot == nil && front.app.windowTitle.isEmpty, "\(front.outline())") }
        // Now behind a small window of another app, beside which it still shows.
        try await fixture.start("patch", ["0", "640", "60", "40", "plain"], in: MacDesktop())
        try await Task.sleep(for: .milliseconds(300))
        // Windows that others left open can come forward, and what they cover is rightly not gray.
        func isCovered() -> Bool {
            let all = WindowServer.windows(), place = all.first { $0.id == secret.id }?.frame ?? secret.frame
            return all.prefix { $0.id != secret.id }.contains { $0.hidesWhatIsBehind && $0.frame.intersection(place) != nil }
        }
        for _ in 0..<5 where isCovered() {
            app.activate()
            try await Task.sleep(for: .milliseconds(300))
            NSRunningApplication(processIdentifier: fixture.processID)?.activate()
            try await Task.sleep(for: .milliseconds(300))
        }
        // On a busy Mac a window is still growing then, and the gray is as large as it was at that moment.
        var size: Rect<ScreenSpace>?
        _ = try await eventually("the window at rest") { () -> Bool? in
            let last = size
            size = WindowServer.windows().first { $0.id == secret.id }?.frame
            try await Task.sleep(for: .milliseconds(100))
            return size == last ? true : nil
        }
        let s = try await perception.pictured()
        let shot = try #require(s.screenshot, "\(s.notes)")
        let c = try #require(Pixels(shot)), at = shot.viewport.toImage(secret.frame.center)
        let grown = try #require(WindowServer.windows().first { $0.id == secret.id })
        let above = WindowServer.windows().prefix { $0.id != grown.id }.filter { $0.frame.intersection(grown.frame) != nil }.map { "\(NSRunningApplication(processIdentifier: $0.processID)?.bundleIdentifier ?? "?") \($0.layer) \($0.frame)" }
        #expect(try isBlotted(grown, in: shot), "\(app.bundleIdentifier ?? "") \(c.color(Int(at.x), Int(at.y))) at \(grown.frame), in front: \(above)")
        print("METRIC excluded_\(app.bundleIdentifier ?? "?") front=\(front.app.bundleID) window=\(secret.frame.size)")
    }

    @Test func ourOwnWindowsAndSingleWindowsAreHidden() async throws {
        let perception = Perception(excluded: []), fixture = FixtureApp()
        let panel = await MainActor.run {
            _ = NSApplication.shared
            let panel = NSPanel(contentRect: NSRect(x: 600, y: 300, width: 200, height: 150), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
            // Above the scene, which on a small display is as large as this place is.
            panel.level = .floating
            panel.orderFrontRegardless()
            return panel
        }
        defer { fixture.stop(); Task { @MainActor in panel.orderOut(nil) } }
        try await fixture.start("hidden", in: MacDesktop())
        #expect(try await leakIsOnScreen(), "our window was never on screen")
        let s = try await perception.pictured()
        #expect(try #require(Pixels(s.screenshot)).leak() == nil)

        // The same for one window of an ordinary app, also one that opens while the capture runs.
        let other = FixtureApp()
        defer { other.stop() }
        try await other.start("patch", ["100", "500", "200", "100"], in: MacDesktop())
        let patch = try await window(of: other.processID)
        await perception.exclude(windows: [patch.id])
        #expect(try await perception.observe(.full()).elements.isEmpty)
        NSRunningApplication(processIdentifier: fixture.processID)?.activate()
        let behind = try await eventually("the other window in front") { let s = try await perception.observe(.full()); return s.app.processID == fixture.processID ? s : nil }
        #expect(try #require(Pixels(behind.screenshot)).leak() == nil)
    }

    /// Whoever asks from a window of ours means the app behind it (0.3.0 sent "This app is private" and no picture, five times of six).
    /// One test app plays us. It hides a moment later as the real one does, or it stays.
    @Test(arguments: [true, false]) func aWindowOfOursIsNeverTheOnlyThingSeen(hides: Bool) async throws {
        let behind = FixtureApp(), ours = FixtureApp()
        defer { ours.stop(); behind.stop() }
        try await behind.start("hidden", in: MacDesktop())
        try await ours.start("patch", ["100", "300", "300", "200"], in: MacDesktop())
        let perception = Perception(excluded: [], own: ours.processID), app = try #require(NSRunningApplication(processIdentifier: ours.processID))
        _ = try await eventually("ours in front") { NSWorkspace.shared.frontmostApplication?.processIdentifier == ours.processID ? true : nil }
        let hiding = Task { try await Task.sleep(for: .milliseconds(150)); if hides { app.hide() } }
        let begun = ContinuousClock.now, s = try await perception.observe(.full())
        let took = (ContinuousClock.now - begun) / .milliseconds(1)
        _ = try? await hiding.value
        print("METRIC past_our_window hides=\(hides) ms=\(Int(took))")
        #expect(s.app.processID == behind.processID && !s.elements.isEmpty, "\(s.app.name) \(s.notes)")
        #expect(took < 3_000)

        // Stop does not wait for it.
        guard !hides else { return }
        let look = Task { try await perception.observe(.elements) }
        try await Task.sleep(for: .milliseconds(100))
        let stopped = ContinuousClock.now
        look.cancel()
        await #expect(throws: (any Error).self) { try await look.value }
        #expect(ContinuousClock.now - stopped < .milliseconds(100))
    }

    private enum Leaving: String, CaseIterable { case stands, quits, hides, minimises, moves }
    /// macOS sometimes leaves a private window in the picture it gives us (board #97), and we cover it where the window list has it. While a
    /// window goes away or moves, that list may not have it any more, or have it elsewhere. What counts is the picture we would send.
    ///
    /// Once as it is, and once as if macOS never left anything out, which shows whether our own cover is enough.
    @Test func aPrivateWindowThatGoesAwayIsInNoPicture() async throws {
        // One for all of it: opened again while it is still going, macOS puts a box over the middle of the screen.
        try await Task.sleep(for: .seconds(1.5)) // the test before may have had it too
        let front = try await openApp("/System/Applications/Calculator.app")
        defer { front.forceTerminate() }
        for how in Leaving.allCases { for helps in [true, false] { try await watch(how, macOSHelps: helps, behind: front) } }
    }

    private func watch(_ how: Leaving, macOSHelps: Bool, behind front: NSRunningApplication) async throws {
        let capture = ScreenCapture { try await ScreenStream.start($0, leavesOut: macOSHelps) }
        // Our test app has no bundle, so its ID is empty, and so the empty ID stands for it.
        let perception = Perception(excluded: [""], capture: capture), secret = FixtureApp()
        defer { secret.stop() }
        let rounds = Int(ProcessInfo.processInfo.environment["LEAVING_ROUNDS"] ?? "") ?? 3, place = CGPoint(x: 120, y: 140)
        var pictures = 0, during = 0, leaks: [String] = [], seen = false
        for round in 0..<rounds {
            try await secret.start("patch", ["\(Int(place.x))", "\(Int(place.y))", "420", "260", "framed"], in: MacDesktop())
            let app = try #require(NSRunningApplication(processIdentifier: secret.processID)), element = AXUIElementCreateApplication(secret.processID)
            let window = try #require(AXTree.element(element, "AXMainWindow") ?? (AXTree.copy(element, "AXWindows") as? [AXUIElement])?.first)
            #expect(await perception.isPrivate(secret.processID))
            front.activate()
            try await Task.sleep(for: .milliseconds(150))
            if round == 0 { seen = try await leakIsOnScreen() }
            // Begins at another moment of the picture each time.
            let act = Task {
                try await Task.sleep(for: .milliseconds(20 + round * 37 % 240))
                switch how {
                case .stands: break
                case .quits: if round.isMultiple(of: 2) { app.terminate() } else { kill(app.processIdentifier, SIGKILL) }
                case .hides: app.hide()
                case .minimises: AXUIElementSetAttributeValue(window, "AXMinimized" as CFString, true as CFTypeRef)
                case .moves:
                    for step in 0..<40 {
                        var to = CGPoint(x: place.x + Double(step % 20) * 30, y: place.y + Double(step % 10) * 20)
                        if let value = AXValueCreate(.cgPoint, &to) { AXUIElementSetAttributeValue(window, "AXPosition" as CFString, value) }
                        try await Task.sleep(for: .milliseconds(12))
                    }
                }
            }
            let end = ContinuousClock.now + .milliseconds(1_800)
            while ContinuousClock.now < end {
                let s = try await perception.observe(.full())
                guard let shot = s.screenshot, let image = Pixels(shot) else { continue }
                pictures += 1
                if let box = image.leak() { leaks.append("round \(round): \(box)") }
            }
            _ = try? await act.value
            during += 1
        }
        print("METRIC private_window_\(how.rawValue) macos_helps=\(macOSHelps) times=\(during) pictures=\(pictures) leaks=\(leaks.count) \(leaks.prefix(4))")
        #expect(seen, "\(how): the window was never on screen")
        #expect(pictures >= rounds, "\(how): too few pictures to say anything")
        #expect(await perception.privateWaits > 0, "\(how): it never waited")
        #expect(leaks.isEmpty, "\(how), macOS helps: \(macOSHelps): \(leaks.count) of \(pictures): \(leaks.prefix(4))")
    }

    /// The Dock draws a small picture of every minimised window, and no list of windows has it (board #106).
    @Test func aMinimisedPrivateWindowIsNotInTheDocksPicture() async throws {
        try await Task.sleep(for: .seconds(1.5))
        let front = try await openApp("/System/Applications/Calculator.app"), secret = FixtureApp(), before = DockTiles.minimised().count
        defer { secret.stop(); front.forceTerminate() }
        try await secret.start("patch", ["120", "140", "420", "260", "framed"], in: MacDesktop())
        let app = AXUIElementCreateApplication(secret.processID)
        let window = try #require(AXTree.element(app, "AXMainWindow") ?? (AXTree.copy(app, "AXWindows") as? [AXUIElement])?.first)
        front.activate()
        AXUIElementSetAttributeValue(window, "AXMinimized" as CFString, true as CFTypeRef)
        // It grows into its place.
        let tile = try await eventually("a small picture in the Dock") {
            let one = DockTiles.minimised(), all = one.count > before ? one : []
            try await Task.sleep(for: .milliseconds(400))
            return all.last.flatMap { DockTiles.minimised().last == $0 && $0.size.width > 10 ? $0 : nil }
        }
        let screen = CGDisplayBounds(CGMainDisplayID())
        func leaks(_ p: Pixels) -> Int {
            let scale = Double(p.width) / screen.width
            var count = 0
            for y in Int(tile.minY * scale)..<Int(tile.maxY * scale) { for x in Int(tile.minX * scale)..<Int(tile.maxX * scale) {
                let c = p.color(x, y)
                if c.r > 150, c.g < 120, c.b > 150 { count += 1 }
            } }
            return count
        }
        let real = leaks(try await unprotectedPicture()), perception = Perception(excluded: [""])
        let start = ContinuousClock.now
        for _ in 0..<50 { _ = DockTiles.minimised() }
        let cost = (ContinuousClock.now - start) / .milliseconds(50)
        let sent = leaks(try #require(Pixels(try await perception.pictured().screenshot)))
        print("METRIC dock_tile frame=\(tile) on_screen=\(real) sent=\(sent) ask_ms=\(cost)")
        #expect(real > 50, "the Dock shows nothing of it, so this says nothing")
        #expect(sent == 0)
    }

    /// The wait is only for what is kept from us. Ordinary apps that start, move and go must not cost a picture.
    @Test func ordinaryWindowsDoNotDelayThePicture() async throws {
        let perception = Perception(excluded: ["com.apple.calculator"]), other = FixtureApp()
        defer { other.stop() }
        var pictures = 0
        for round in 0..<4 {
            let look = Task { () async -> Int in
                var count = 0
                while !Task.isCancelled { if let s = try? await perception.observe(.full()), s.screenshot != nil { count += 1 } }
                return count
            }
            try await other.start("patch", ["\(100 + round * 40)", "140", "300", "200", "plain", "framed"], in: MacDesktop())
            try await Task.sleep(for: .milliseconds(400))
            other.stop()
            try await Task.sleep(for: .milliseconds(200))
            look.cancel()
            pictures += await look.value
        }
        print("METRIC ordinary_windows pictures=\(pictures) waits=\(await perception.privateWaits)")
        #expect(await perception.privateWaits == 0 && pictures > 4)
    }

    /// A real administrator prompt, found by the name the window server gives and not by our own list.
    @Test func authenticationPromptsAreHidden() async throws {
        // Something the prompt cannot be mistaken for, whatever else is on this desktop.
        let backdrop = FixtureApp()
        defer { backdrop.stop() }
        try await backdrop.start("patch", ["200", "80", "880", "620"], in: MacDesktop())
        try await Task.sleep(for: .milliseconds(300)) // the windows of the last test are still closing
        let before = try await unprotectedPicture(), perception = Perception(excluded: [])
        let prompt = try TestApp("/usr/bin/osascript", ["-e", "do shell script \"true\" with administrator privileges"])
        defer {
            // On a slow Mac it may come after we have given up, and would then lie over all tests that follow.
            for _ in 0..<50 where Self.owner(named: "SecurityAgent") == nil { usleep(100_000) }
            prompt.stop()
            quit("com.apple.SecurityAgent")
        }
        let agent = try await eventually("a prompt") { Self.owner(named: "SecurityAgent") }
        let s = try await eventually("the prompt in front") { () async throws -> Snapshot? in
            let s = try await perception.pictured()
            return s.app.processID == agent ? s : nil
        }
        #expect(s.elements.isEmpty && s.screenshot == nil && s.app.windowTitle.isEmpty, "\(s.outline())")

        // Nothing else has to come to the front for this: the picture alone, with what perception would hide.
        try await Task.sleep(for: .milliseconds(300))
        let windows = WindowServer.windows(), frame = try #require(windows.first { $0.processID == agent }?.frame)
        let area = Rect<ScreenSpace>(CGDisplayBounds(CGMainDisplayID()))
        // No picture at all also keeps the secret: that is the answer when macOS cannot leave the prompt out.
        let hidden = await perception.privateProcesses(in: windows)
        let taken: Frame?
        do { taken = try await perception.capture.frame(of: CGMainDisplayID(), area: area, limits: .standard, hiding: hidden, windows: [], after: .now) } catch is CaptureError { taken = nil }
        let ours = taken.flatMap(Picture.init).flatMap { Pixels($0.screenshot()) }, open = try await unprotectedPicture()
        /// How much of the prompt's place looks different from before.
        func difference(_ picture: Pixels) -> Double {
            var different = 0
            for i in 1..<20 {
                for j in 1..<20 {
                    let x = (frame.minX + frame.size.width * Double(i) / 20) / area.size.width, y = (frame.minY + frame.size.height * Double(j) / 20) / area.size.height
                    let a = picture.color(Int(x * Double(picture.width)), Int(y * Double(picture.height)))
                    let b = before.color(Int(x * Double(before.width)), Int(y * Double(before.height)))
                    let distance: Int = abs(a.r - b.r) + abs(a.g - b.g) + abs(a.b - b.b)
                    if distance > 60 { different += 1 }
                }
            }
            return Double(different) / 361
        }
        print("METRIC auth_prompt shown=\(difference(open)) in_ours=\(ours.map(difference) as Any) frame=\(frame.size)")
        #expect(difference(open) > 0.5, "the prompt was never on screen")
        #expect(hidden.contains(agent) && ours.map(difference) ?? 0 < 0.02)
    }

    static func owner(named name: String) -> pid_t? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.first { $0[kCGWindowOwnerName as String] as? String == name }?[kCGWindowOwnerPID as String] as? pid_t
    }

    /// An app that hangs cannot say whether it shows a password field.
    @Test func windowsThatCannotBeCheckedAreNotShown() async throws {
        let perception = Perception(excluded: []), hung = FixtureApp(), front = FixtureApp()
        var isStopped = false
        defer {
            if isStopped { kill(hung.processID, SIGCONT) }
            hung.stop()
            front.stop()
        }
        try await hung.start("patch", ["300", "300", "300", "200"], in: MacDesktop())
        let secret = try await window(of: hung.processID)
        try await front.start("patch", ["0", "640", "60", "40", "plain"], in: MacDesktop())
        isStopped = kill(hung.processID, SIGSTOP) == 0
        #expect(try await leakIsOnScreen(), "the window was never on screen")
        let s = try await perception.pictured(), shot = try #require(s.screenshot, "\(s.notes)")
        #expect(try #require(Pixels(shot)).leak() == nil)
        #expect(try isBlotted(secret, in: shot))
        #expect(!AXTree.passwords(inPage: AXUIElementCreateApplication(hung.processID)).isComplete)
    }

    @Test func aProcessNobodyKnowsIsPrivateAndTheDesktopIsNot() async throws {
        let perception = Perception(excluded: []), unknown = try TestApp("/bin/sleep", ["30"])
        defer { unknown.stop() }
        #expect(NSRunningApplication(processIdentifier: unknown.processID) == nil, "macOS knows it, so this proves nothing")
        #expect(await perception.isPrivate(unknown.processID))
        let others = await perception.privateProcesses(in: WindowServer.windows()).subtracting([getpid()])
        #expect(others.isEmpty, "menu bar, Dock or Finder would be hidden: \(others)")
    }
} }
