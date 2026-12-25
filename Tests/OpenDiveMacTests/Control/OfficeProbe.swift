import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import Testing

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
        var s = try await show("start") { ["TextField", "ComboBox", "TextArea", "Table"].contains($0.role) || ["A1", "B5", "B2", "A2"].contains($0.label) }
        var roles: [String: Int] = [:]
        for e in s.elements { roles[e.role, default: 0] += 1 }
        print("METRIC office roles=\(roles)")
        print("METRIC office lines=\(s.outline().split(separator: "\n").dropFirst(60).prefix(12))")
        for name in ["B5", "A2"] {
            guard let cell = s.elements.last(where: { $0.label == name && $0.role != "TextField" && $0.role != "ComboBox" }) else { print("METRIC office no cell \(name)"); continue }
            print("METRIC office click \(name): \(String(describing: try await d.attempt { _ in .click(.element(cell.id)) }))")
            try await Task.sleep(for: .milliseconds(500))
            s = try await show("after \(name)") { ["TextField", "ComboBox"].contains($0.role) }
        }
        NSRunningApplication.runningApplications(withBundleIdentifier: "org.libreoffice.script").forEach { $0.forceTerminate() }
    }
} }
