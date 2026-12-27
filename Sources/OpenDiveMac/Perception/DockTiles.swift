import AppKit
import ApplicationServices
import OpenDiveCore

/// A minimised window stays in the Dock as a small picture of itself, which the Dock draws. Leaving out the window or its app does not
/// take it away, and accessibility says where it is but not whose.
enum DockTiles {
    static func minimised() -> [Rect<ScreenSpace>] {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return [] }
        let lists = AXTree.copy(AXUIElementCreateApplication(dock.processIdentifier), "AXChildren") as? [AXUIElement] ?? []
        return lists.flatMap { AXTree.copy($0, "AXChildren") as? [AXUIElement] ?? [] }
            .filter { AXTree.copy($0, "AXSubrole") as? String == "AXMinimizedWindowDockItem" }.compactMap(AXTree.frame)
    }
}
