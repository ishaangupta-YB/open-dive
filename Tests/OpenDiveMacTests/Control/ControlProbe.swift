import AppKit
import ApplicationServices
import OpenDiveCore
@testable import OpenDiveMac
import Testing

/// Temporary: what tells a native text field from one that only claims to be.
extension Live { @Suite struct ControlProbe {
    @Test func textAttributes() async throws {
        func names(_ pid: pid_t) -> String {
            guard let e = AXTree.element(AXUIElementCreateApplication(pid), "AXFocusedUIElement") else { return "no focus" }
            var list: CFArray?
            AXUIElementCopyAttributeNames(e, &list)
            return "\(AXTree.copy(e, "AXRole") as? String ?? "") settable=\(e.canSet("AXSelectedText")) \((list as? [String] ?? []).sorted())"
        }
        print("METRIC session \(CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:])")
        let desktop = MacDesktop()
        do {
            let stage = try await Stage("fields", in: desktop)
            for f in ["Plain", "Correcting"] { try await stage.run("clear \(f)"); print("METRIC names_\(f) \(names(stage.app.processID))") }
        }
        do {
            let stage = try await Stage("web", in: desktop)
            try await stage.wait(for: "ready") { $0.kind == "web" }
            try await stage.run("reset")
            print("METRIC names_web \(names(stage.app.processID))")
        }
        guard let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else { return }
        let process = Process()
        process.executableURL = chrome.appending(path: "Contents/MacOS/Google Chrome")
        process.arguments = ["--no-first-run", "--no-default-browser-check", "--force-renderer-accessibility", "--user-data-dir=\(NSTemporaryDirectory())p1b-\(UUID().uuidString)", "about:blank"]
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { kill(process.processIdentifier, SIGKILL) }
        let pid = process.processIdentifier
        for _ in 0..<60 {
            NSRunningApplication(processIdentifier: pid)?.activate()
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(try await desktop.attempt { _ in .key(.character("l"), modifiers: .command) } == nil)
        try await Task.sleep(for: .milliseconds(300))
        print("METRIC names_omnibox \(names(pid))")
        if let e = AXTree.element(AXUIElementCreateApplication(pid), "AXFocusedUIElement") {
            let error = AXUIElementSetAttributeValue(e, "AXSelectedText" as CFString, "inserted" as CFString)
            try await Task.sleep(for: .milliseconds(200))
            print("METRIC omnibox_insert err=\(error.rawValue) value=\(AXTree.copy(e, "AXValue") as? String ?? "nil")")
            print("METRIC omnibox_type \(String(describing: try await desktop.attempt { _ in .type("typed text") })) value=\(AXTree.copy(e, "AXValue") as? String ?? "nil")")
        }
    }
}
}
