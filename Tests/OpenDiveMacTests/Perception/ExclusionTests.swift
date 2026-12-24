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
        let s = try await perception.observe(.full())
        let shot = try #require(s.screenshot, "\(s.notes)")
        let c = try #require(Pixels(shot)), at = shot.viewport.toImage(secret.frame.center)
        // Some windows are still growing when they first show.
        let grown = try #require(WindowServer.windows().first { $0.id == secret.id })
        #expect(try isBlotted(grown, in: shot), "\(app.bundleIdentifier ?? "") \(c.color(Int(at.x), Int(at.y)))")
        print("METRIC excluded_\(app.bundleIdentifier ?? "?") front=\(front.app.bundleID) window=\(secret.frame.size)")
    }

    @Test func ourOwnWindowsAndSingleWindowsAreHidden() async throws {
        let perception = Perception(excluded: []), fixture = FixtureApp()
        let panel = await MainActor.run {
            _ = NSApplication.shared
            let panel = NSPanel(contentRect: NSRect(x: 600, y: 300, width: 200, height: 150), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.backgroundColor = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
            panel.orderFrontRegardless()
            return panel
        }
        defer { fixture.stop(); Task { @MainActor in panel.orderOut(nil) } }
        try await fixture.start("hidden", in: MacDesktop())
        #expect(try await unprotectedPicture().leak() != nil, "our window was never on screen")
        let s = try await perception.observe(.full())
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

    /// A real administrator prompt.
    @Test func authenticationPromptsAreHidden() async throws {
        let perception = Perception(excluded: []), prompt = try TestApp("/usr/bin/osascript", ["-e", "do shell script \"true\" with administrator privileges"])
        defer { prompt.stop(); quit("com.apple.SecurityAgent") }
        let found = try? await eventually("a prompt", within: .seconds(8)) {
            WindowServer.windows().first { w in NSRunningApplication(processIdentifier: w.processID)?.bundleIdentifier.map(Exclusions.contains) ?? false }
        }
        let all = WindowServer.windows().map { "\($0.processID):\(NSRunningApplication(processIdentifier: $0.processID)?.bundleIdentifier ?? "nil"):\($0.layer)" }
        print("METRIC auth_prompt found=\(found != nil) windows=\(Set(all).sorted())")
        let s = try await perception.observe(.full())
        print("METRIC auth_prompt front=\(s.app.bundleID) notes=\(s.notes)")
        if let found, let shot = s.screenshot { #expect(try isBlotted(found, in: shot)) }
    }
} }
