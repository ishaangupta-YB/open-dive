import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import Testing

extension Live { @Suite struct BannerTests {
    /// The window of a notification is as large as the screen, although only its corner shows anything.
    @Test func aNotificationOnlyCoversItself() async throws {
        let p = try Process.run(URL(filePath: "/usr/bin/osascript"), arguments: ["-e", "display notification \"for a test\" with title \"Banner\""])
        while p.isRunning { usleep(5_000) }
        for t in 0..<12 {
            try await Task.sleep(for: .milliseconds(500))
            let nc = WindowServer.windows().filter { NSRunningApplication(processIdentifier: $0.processID)?.bundleIdentifier == "com.apple.notificationcenterui" }
            var line = "METRIC banner t=\(t) windows=\(nc.map { "\($0.layer) \($0.frame.minX),\($0.frame.minY) \($0.frame.size.width)x\($0.frame.size.height) opaque=\($0.isOpaque)" })"
            for (x, y) in [(400, 300), (640, 600), (1100, 80), (1200, 300)] as [(Float, Float)] {
                var hit: AXUIElement?
                let e = AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), x, y, &hit)
                line += " | \(x),\(y): \(e.rawValue) " + (hit.map { h in "\(NSRunningApplication(processIdentifier: h.processID)?.bundleIdentifier ?? "\(h.processID)") \(AXTree.copy(h, "AXRole") as? String ?? "?") \(AXTree.copy(h, "AXSubrole") as? String ?? "") \(AXTree.frame(of: h).map { "\($0.minX),\($0.minY) \($0.size.width)x\($0.size.height)" } ?? "?")" } ?? "none")
            }
            print(line)
        }
    }
} }
