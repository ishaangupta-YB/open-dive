// tidy.swift: clears the screen before tests that look at it. After a restart macOS opens again whatever was open, and one colourful
// icon in System Settings looks like a leak. Hides apps and quits none. Closes the windows of Finder that show folders of our own tests.
import AppKit
import ApplicationServices

func copy(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
}

// The frame of ⌘⇧5 lies over everything and darkens it. A model opened it once to see better, and it spoiled the next whole run.
let frame = Process()
frame.executableURL = URL(filePath: "/usr/bin/pkill")
frame.arguments = ["-f", "screencapture -.* keyboard.interactive"]
try? frame.run()
frame.waitUntilExit()
if frame.terminationStatus == 0 { print("closed: the frame for a screenshot") }

for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.processIdentifier != getpid() {
    if app.bundleIdentifier == "com.apple.finder" {
        for window in copy(AXUIElementCreateApplication(app.processIdentifier), "AXWindows") as? [AXUIElement] ?? [] {
            // "T" is the folder for temporary files, where every test works, and "To sort" the one of the gate.
            // Keys that a test posts while Finder is in front can open AirDrop.
            let isOurs = ["T", "To sort", "Projects", "AirDrop"].contains(copy(window, "AXTitle") as? String)
            // A preview opens when a test's space bar reaches Finder, and then lies over everything.
            guard isOurs || copy(window, "AXSubrole") as? String == "Quick Look", let button = copy(window, "AXCloseButton") else { continue }
            AXUIElementPerformAction(button as! AXUIElement, "AXPress" as CFString)
        }
    }
    print("hidden:", app.localizedName ?? "?", app.hide())
}
RunLoop.main.run(until: .now + 1)
