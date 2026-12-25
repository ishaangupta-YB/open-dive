import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import Testing

extension MacDesktop { fileprivate func handleForProbe(_ id: ElementID) async throws -> AXUIElement { try await handleRef(id) } }

extension Live { @Suite struct OfficeProbe {
    @Test func whatASpreadsheetSays() async throws {
        let home = FileManager.default.homeDirectoryForCurrentUser, app = home.appending(path: "od/LibreOffice.app"), file = home.appending(path: "od/gate/Sales.ods")
        let c = NSWorkspace.OpenConfiguration()
        c.arguments = ["--norestore", "--nologo"]
        _ = try await NSWorkspace.shared.open([file], withApplicationAt: app, configuration: c)
        let d = MacDesktop()
        for _ in 0..<60 { if let s = try? await d.observe(.elements), s.app.name.contains("LibreOffice"), s.elements.count > 60 { break }; try await Task.sleep(for: .milliseconds(500)) }
        try await Task.sleep(for: .seconds(2))
        func show(_ tag: String, _ keep: (UIElement) -> Bool) async throws -> Snapshot {
            let s = try await d.observe(.elements)
            print("METRIC office \(tag) n=\(s.elements.count) bytes=\(s.outline().utf8.count) title=\(s.app.windowTitle) focus=\(s.elements.filter(\.isFocused).map { "\($0.role) \($0.label)=\($0.value ?? "nil") \($0.frame.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.size.width))x\(Int($0.size.height))" } ?? "-")" })")
            for e in s.elements.filter(keep).prefix(14) { print("METRIC office   \(e.id) \(e.role)/\(e.subrole) \"\(e.label)\"=\(e.value ?? "nil") parent=\(e.parent.map { s.elements[$0].role + " " + s.elements[$0].label } ?? "-") \(e.frame.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.size.width))x\(Int($0.size.height))" } ?? "-") sel=\(e.isSelected) hints=\(e.hints.prefix(3))") }
            return s
        }
        var s = try await show("start") { ["ComboBox", "TextArea"].contains($0.role) }
        for name in ["B5", "A2", "C7"] {
            guard let cell = s.elements.first(where: { $0.label == name }) else { print("METRIC office no cell \(name)"); continue }
            var names: CFArray?
            if let h = try? await d.handleForProbe(cell.id) { AXUIElementCopyActionNames(h, &names) }
            print("METRIC office click \(name) actions=\(names as? [String] ?? []): \(String(describing: try await d.attempt { s in .click(.element(try s.id(name))) }))")
            for ms in [50, 400] { try await Task.sleep(for: .milliseconds(ms)); s = try await show("after \(name) \(ms)") { ["ComboBox"].contains($0.role) && $0.frame.map { $0.minX < 300 } ?? false } }
        }
        if let box = s.elements.first(where: { $0.role == "ComboBox" && $0.frame.map { $0.minX < 300 && $0.minY > 150 } ?? false }) {
            print("METRIC office box \(box)")
            print("METRIC office set: \(String(describing: try await d.attempt { s in .setValue(s.elements.first { $0.role == "ComboBox" && $0.frame == box.frame }!.id, "A1:B5") }))")
            try await Task.sleep(for: .milliseconds(300))
            s = try await show("after set") { $0.role == "ComboBox" || $0.isFocused }
            print("METRIC office enter: \(String(describing: try await d.attempt { _ in .key(.enter) }))")
            try await Task.sleep(for: .milliseconds(300))
            s = try await show("after enter") { $0.role == "ComboBox" && $0.frame == box.frame || $0.isFocused || $0.isSelected }
        }
        NSRunningApplication.runningApplications(withBundleIdentifier: "org.libreoffice.script").forEach { $0.forceTerminate() }
    }
} }
