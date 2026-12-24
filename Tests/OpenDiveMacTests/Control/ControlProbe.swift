import ApplicationServices
import OpenDiveCore
@testable import OpenDiveMac
import Testing

/// Temporary: which accessibility action really scrolls a native view.
extension Live { @Suite struct ControlProbe {
    @Test func scrolling() async throws {
        let stage = try await Stage("controls", in: MacDesktop()), s = try await MacDesktop().observe(.elements)
        let p = try s.center("Page")
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit)
        guard let area = hit?.ancestors.first(where: { AXTree.copy($0, "AXRole") as? String == "AXScrollArea" }) else { return }
        func moved() async throws -> String {
            try await Task.sleep(for: .milliseconds(400))
            return stage.records("scrolled").last?.words.joined(separator: ",") ?? "nothing"
        }
        for name in ["AXScrollDownByPage", "AXScrollRightByPage", "AXScrollDownByPage"] {
            print("METRIC \(name) err=\(AXUIElementPerformAction(area, name as CFString).rawValue) at=\(try await moved())")
        }
        guard let bar = AXTree.element(area, "AXVerticalScrollBar") else { print("METRIC no bar"); return }
        print("METRIC bar value=\(String(describing: AXTree.copy(bar, "AXValue"))) settable=\(bar.canSet("AXValue"))")
        for part in AXTree.copy(bar, "AXChildren") as? [AXUIElement] ?? [] {
            let size = AXTree.live(part)?.frame?.size
            print("METRIC part \(AXTree.copy(part, "AXSubrole") as? String ?? AXTree.copy(part, "AXRole") as? String ?? "") size=\(String(describing: size)) press=\(AXUIElementPerformAction(part, "AXPress" as CFString).rawValue) at=\(try await moved())")
        }
        print("METRIC bar_set err=\(AXUIElementSetAttributeValue(bar, "AXValue" as CFString, 0.5 as CFNumber).rawValue) at=\(try await moved())")
    }
}
}
