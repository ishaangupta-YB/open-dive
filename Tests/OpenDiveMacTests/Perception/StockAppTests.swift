import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

extension Live { @Suite struct StockAppTests {
    static let apps = ["Calculator", "Notes", "Reminders", "Calendar", "Contacts", "System Settings", "Font Book", "Dictionary", "Stickies", "Maps", "Freeform", "Shortcuts", "Clock",
                       "Books", "Music", "Voice Memos", "Automator", "Preview", "TextEdit", "Chess", "Photo Booth", "Utilities/Activity Monitor", "Utilities/Disk Utility", "Utilities/Console",
                       "Utilities/Digital Color Meter", "Utilities/Script Editor", "Utilities/System Information", "Utilities/Grapher"]
    static let controls: Set<String> = ["Button", "CheckBox", "RadioButton", "PopUpButton", "MenuButton", "TextField", "TextArea", "ComboBox", "Slider", "Link", "DisclosureTriangle",
                                        "Incrementor", "MenuBarItem", "ColorWell", "Switch"]

    /// Some apps open long after we gave up on them, and macOS may put up a box, "The file can't be found". On GitHub such
    /// a box covered the same spot for the rest of the run, and 143 typing tests were refused there.
    static func cleanUp() async throws {
        let ours = Set(apps.map { "/System/Applications/\($0).app" })
        for _ in 0..<6 {
            for app in NSWorkspace.shared.runningApplications where ours.contains(app.bundleURL?.path ?? "") { app.forceTerminate() }
            for agent in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.coreservices.uiagent") {
                for window in AXTree.copy(AXUIElementCreateApplication(agent.processIdentifier), "AXWindows") as? [AXUIElement] ?? [] {
                    guard let ok = (AXTree.copy(window, "AXChildren") as? [AXUIElement])?.first(where: { AXTree.copy($0, "AXTitle") as? String == "OK" }) else { continue }
                    AXUIElementPerformAction(ok, "AXPress" as CFString)
                }
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        try refuseBehindADialog()
    }

    /// Asks macOS what lies under a grid of points, which does not use our tree at all, and looks each control up in it.
    @Test func controlsInStockAppsResolve() async throws {
        let perception = Perception(excluded: [])
        // Twenty apps take a minute, so that many only in acceptance runs.
        let wanted = isFullRun ? 20 : 4
        var hits = 0, total = 0, tested = 0
        for name in Self.apps where tested < wanted {
            let begun = uptime()
            guard let app = try? await openApp("/System/Applications/\(name).app") else {
                print("METRIC stock_\(name) did not open")
                continue
            }
            defer { app.forceTerminate() }
            guard var s = try? await eventually("\(name)", within: .seconds(4), { () async throws -> Snapshot? in let s = try await perception.observe(.elements); return s.app.processID == app.processIdentifier && s.app.windowID != 0 ? s : nil }) else {
                print("METRIC stock_\(name) shows no window: \(Set(WindowServer.windows().filter { $0.layer >= 0 && $0.layer < 20 }.map(\.processID))) front=\(String(describing: Perception.front())) pid=\(app.processIdentifier)")
                continue
            }
            let opened = milliseconds(since: begun)
            try await Task.sleep(for: .milliseconds(300))
            var found: Set<AXHandle> = [], missed: [String] = [], all: Set<AXHandle> = []
            let start = uptime()
            s = try await perception.observe(.elements)
            let read = milliseconds(since: start)
            guard let window = s.elements.first?.frame else { continue }
            let ours = Set(await perception.handles(of: s))
            for row in 0..<16 {
                for column in 0..<24 {
                    let p = Point<ScreenSpace>(x: window.minX + (Double(column) + 0.5) * window.size.width / 24, y: window.minY + (Double(row) + 0.5) * window.size.height / 16)
                    guard let hit = AXTree.live(at: p), hit.processID == app.processIdentifier, Self.controls.contains(hit.role), all.insert(hit.handle).inserted else { continue }
                    if ours.contains(hit.handle) { found.insert(hit.handle) } else { missed.append("\(hit.role) '\(hit.label.prefix(20))' \(hit.frame.map { "\($0.minX),\($0.minY) \($0.size.width)x\($0.size.height)" } ?? "-")") }
                }
            }
            tested += 1
            hits += found.count
            total += all.count
            print("METRIC stock_\(name.replacingOccurrences(of: " ", with: "_")) resolved=\(found.count)/\(all.count) elements=\(s.elements.count) read_ms=\(Int(read)) open_ms=\(Int(opened)) notes=\(s.notes.count) missed=\(missed.prefix(4))")
        }
        try await Self.cleanUp()
        print("METRIC stock_total apps=\(tested) resolved=\(hits)/\(total)")
        #expect(tested >= wanted)
        #expect(Double(hits) >= 0.9 * Double(total))
    }
} }

extension Perception {
    func handles(of s: Snapshot) -> [AXHandle] { s.elements.compactMap { try? handle($0.id) } }
}
