import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import Testing

extension Live { @Suite struct LaunchTests {
    static func close(_ bundleID: String) {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) { app.forceTerminate() }
    }

    @Test func appsOpenByNameAndAreInFrontAfterwards() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        defer { Self.close("com.apple.TextEdit"); Self.close("com.apple.calculator") }
        for (name, id) in [("TextEdit", "com.apple.TextEdit"), ("calculator", "com.apple.calculator"), ("com.apple.TextEdit", "com.apple.TextEdit")] {
            let start = uptime()
            #expect(try await desktop.attempt { _ in .openApp(name) } == nil)
            print("METRIC open_\(name)_ms \(Int(milliseconds(since: start)))")
            #expect(Perception.front().flatMap { NSRunningApplication(processIdentifier: $0.processID)?.bundleIdentifier } == id)
        }
        #expect(try await desktop.attempt { _ in .openApp("No Such App") } == .appNotFound("No Such App"))
        for name in ["Passwords", "Keychain Access"] {
            guard case .unsupported? = try await desktop.attempt({ _ in .openApp(name) }) else { Issue.record("\(name) was not refused"); continue }
        }
        _ = stage
    }

    @Test func aStoppedLaunchStaysInTheBackground() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop), s = try await desktop.observe(.elements)
        Self.close("com.apple.TextEdit")
        defer { Self.close("com.apple.TextEdit") }
        try await Task.sleep(for: .milliseconds(300))
        let work = Task { try await desktop.perform(.openApp("TextEdit"), in: s) }
        try await Task.sleep(for: .milliseconds(30))
        await desktop.releaseAll()
        guard case .failure = await work.result else { Issue.record("the launch was not stopped"); return }
        try await Task.sleep(for: .milliseconds(1500))
        #expect(Perception.front()?.processID == stage.app.processID)
    }

    @Test func linksOpenInTheBrowser() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        let url = try #require(URL(string: "http://127.0.0.1:9/")), browser = try #require(NSWorkspace.shared.urlForApplication(toOpen: url).flatMap { Bundle(url: $0)?.bundleIdentifier })
        defer { Self.close(browser) }
        #expect(try await desktop.attempt { _ in .openURL(url) } == nil)
        #expect(Perception.front().flatMap { NSRunningApplication(processIdentifier: $0.processID)?.bundleIdentifier } == browser)
        _ = stage
    }
}
}
