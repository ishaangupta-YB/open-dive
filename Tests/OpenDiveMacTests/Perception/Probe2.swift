import AppKit
import ApplicationServices
@testable import OpenDiveMac
import OpenDiveCore
import Testing

func pageFile() throws -> URL {
    let file = FileManager.default.temporaryDirectory.appending(path: "opendive-secure.html")
    try """
    <!doctype html><title>Secure page</title><h1>Sign in</h1><p>plain text</p><p style="opacity:0">clear text</p>
    <p style="position:absolute;left:-9999px">outside text</p><p style="display:none">gone text</p>
    <label>User <input id=u value=bob></label>
    <label>Password <input id=p type=password value="canary-7Q2x" autofocus style="background:#ff00ff;color:#000;border:0;outline:0;width:200px;height:30px"></label>
    <button>Continue</button><a href="https://example.com">Link here</a><div style="height:3000px"></div><p>far below</p>
    """.write(to: file, atomically: true, encoding: .utf8)
    return file
}

func webArea(_ e: AXUIElement, depth: Int = 0) -> AXUIElement? {
    if AXTree.copy(e, "AXRole") as? String == "AXWebArea" { return e }
    guard depth < 30 else { return nil }
    for c in AXTree.copy(e, "AXChildren") as? [AXUIElement] ?? [] { if let w = webArea(c, depth: depth + 1) { return w } }
    return nil
}

extension Live { @Suite struct PerceptionProbeWeb {
    func web(_ name: String, _ path: String, arguments: [String], poke: String?) async throws {
        let t = ContinuousClock.now
        let app = try await openApp(path, [pageFile()], arguments: arguments)
        try await watch(name, app.processIdentifier, poke: poke, since: t)
        app.forceTerminate()
        try await Task.sleep(for: .milliseconds(300))
    }

    func watch(_ name: String, _ pid: pid_t, poke: String?, since t: ContinuousClock.Instant) async throws {
        let ax = AXUIElementCreateApplication(pid)
        var poked = false, ready = false
        while msSince(t) < 25_000 {
            if let w = AXTree.element(ax, "AXFocusedWindow") ?? AXTree.element(ax, "AXMainWindow") {
                if !poked, let poke { p("web.\(name) window_ms=\(msSince(t)) poke \(poke)=\(AXUIElementSetAttributeValue(ax, poke as CFString, true as CFBoolean).rawValue)"); poked = true }
                if let area = webArea(w), let kids = AXTree.copy(area, "AXChildren") as? [AXUIElement], !kids.isEmpty {
                    p("web.\(name) ready_ms=\(msSince(t)) kids=\(kids.count)")
                    ready = true
                    break
                }
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        if !ready { p("web.\(name) never ready") }
        try await Task.sleep(for: .milliseconds(300))
        p("web.\(name) \(secureInputOwner()) pid=\(pid)")
        if let w = AXTree.element(ax, "AXFocusedWindow") {
            var limit = 90; dump(w, limit: &limit, max: 24)
            for _ in 0..<2 { let t = ContinuousClock.now; let r = try AXTree.read(w, generation: 1); p("web.\(name) read_ms=\(msSince(t)) elements=\(r.elements.count)") }
        } else { p("web.\(name) no focused window") }
        dumpWindows(name)
    }

    @Test func browsers() async throws {
        try await web("safari", "/Applications/Safari.app", arguments: [], poke: nil)
        let profile = NSTemporaryDirectory() + "chrome-\(UUID().uuidString)"
        let flags = ["--user-data-dir=\(profile)", "--no-first-run", "--no-default-browser-check"]
        try await web("chrome_manual", "/Applications/Google Chrome.app", arguments: flags, poke: "AXManualAccessibility")
        try await web("chrome_enhanced", "/Applications/Google Chrome.app", arguments: flags, poke: "AXEnhancedUserInterface")
    }

    @Test func electron() async throws {
        let t = ContinuousClock.now
        let file = try pageFile(), run = Process()
        run.executableURL = URL(filePath: "/bin/zsh")
        run.arguments = ["-lc", "cd /tmp && npx --yes electron@latest '\(file.path)'"]
        try run.run()
        var app: NSRunningApplication?
        while msSince(t) < 90_000, app == nil {
            app = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == "com.github.Electron" }
            try await Task.sleep(for: .milliseconds(200))
        }
        p("electron.launch_ms \(msSince(t)) \(app?.bundleURL?.path ?? "none")")
        if let app {
            app.activate()
            try await watch("electron", app.processIdentifier, poke: "AXManualAccessibility", since: .now)
            app.forceTerminate()
        }
        run.terminate()
    }

    @Test func stockApps() async throws {
        let system = (try? FileManager.default.contentsOfDirectory(atPath: "/System/Applications")) ?? []
        p("apps.system \(system.sorted().joined(separator: ","))")
        p("apps.utilities \(((try? FileManager.default.contentsOfDirectory(atPath: "/System/Applications/Utilities")) ?? []).sorted().joined(separator: ","))")
        p("apps.local \(((try? FileManager.default.contentsOfDirectory(atPath: "/Applications")) ?? []).sorted().joined(separator: ","))")
        let names = ["Calculator", "Notes", "Reminders", "Calendar", "Contacts", "System Settings", "Font Book", "Dictionary", "Stickies", "Maps", "Weather", "Freeform", "Shortcuts",
                     "Clock", "Books", "Photos", "Music", "News", "Stocks", "Voice Memos", "Home", "Automator", "Passwords", "Utilities/Activity Monitor", "Utilities/Disk Utility", "Utilities/Console",
                     "Utilities/Digital Color Meter", "Utilities/Script Editor", "Utilities/System Information", "Utilities/Grapher", "Utilities/Keychain Access"]
        for name in names {
            let t = ContinuousClock.now
            guard let app = try? await openApp("/System/Applications/\(name).app") else { p("app.\(name) will not open"); continue }
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            var w: AXUIElement?
            while w == nil, msSince(t) < 6_000 { w = AXTree.element(ax, "AXFocusedWindow"); try await Task.sleep(for: .milliseconds(50)) }
            let ready = msSince(t)
            try await Task.sleep(for: .milliseconds(400))
            if let w {
                let t = ContinuousClock.now
                let r = try AXTree.read(w, generation: 1)
                p("app.\(name) window_ms=\(Int(ready)) read_ms=\(msSince(t)) elements=\(r.elements.count) roles=\(Dictionary(grouping: r.elements, by: \.role).mapValues(\.count).sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",")) bundle=\(app.bundleIdentifier ?? "-")")
            } else { p("app.\(name) no window after 6 s bundle=\(app.bundleIdentifier ?? "-")") }
            app.forceTerminate()
        }
    }
} }
