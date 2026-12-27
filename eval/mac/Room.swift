import AppKit
import ApplicationServices

// What may stand in front of everything else. Also used by eval/divemac, through a link.

/// Notifications that stay until somebody closes them: installing test apps leaves some, and they cover the window.
@MainActor func closeNotifications() {
    guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first else { return }
    func get(_ e: AXUIElement, _ name: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, name as CFString, &v); return v }
    func visit(_ e: AXUIElement, _ depth: Int = 0) {
        if (get(e, "AXSubrole") as? String)?.hasPrefix("AXNotificationCenter") == true {
            var names: CFArray?
            AXUIElementCopyActionNames(e, &names)
            if let close = (names as? [String])?.first(where: { $0.contains("Close") || $0.contains("Clear") }) { AXUIElementPerformAction(e, close as CFString); return }
        }
        if depth < 12 { for child in get(e, "AXChildren") as? [AXUIElement] ?? [] { visit(child, depth + 1) } }
    }
    for window in get(AXUIElementCreateApplication(app.processIdentifier), "AXWindows") as? [AXUIElement] ?? [] { visit(window) }
}

/// A question of macOS itself over the middle of the screen, left by whoever was there before. The driver rightly does nothing under
/// one, so such a round is void, whether it passed or not, and says whose box it was.
func boxOfMacOS() -> String? {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.lazy.compactMap { w -> String? in
        guard (w[kCGWindowLayer as String] as? Int ?? 0) > 0, let name = w[kCGWindowOwnerName as String] as? String, ["UserNotificationCenter", "CoreServicesUIAgent"].contains(name) else { return nil }
        return name
    }.first
}
