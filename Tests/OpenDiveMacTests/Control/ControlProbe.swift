import AppKit
import ApplicationServices
import OpenDiveCore
@testable import OpenDiveMac
import Testing

/// Temporary: is there a way to put text into a web field that is not auto-corrected?
extension Live { @Suite struct ControlProbe {
    static func parameterized(_ e: AXUIElement) -> [String] {
        var list: CFArray?
        AXUIElementCopyParameterizedAttributeNames(e, &list)
        return (list as? [String] ?? []).sorted()
    }
    static func actions(_ e: AXUIElement) -> [String] {
        var list: CFArray?
        AXUIElementCopyActionNames(e, &list)
        return (list as? [String] ?? []).sorted()
    }

    @Test func webInsertion() async throws {
        let desktop = MacDesktop(), stage = try await Stage("web", in: desktop)
        try await stage.wait(for: "ready") { $0.kind == "web" }
        try await stage.run("reset")
        try await Task.sleep(for: .milliseconds(200))
        guard let e = AXTree.element(AXUIElementCreateApplication(stage.app.processID), "AXFocusedUIElement") else { return }
        print("METRIC web_parameterized \(Self.parameterized(e))")
        let text = "say \"hi\" now"
        var range = CFRange(location: 0, length: 0)
        var out: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(e, "AXReplaceRangeWithText" as CFString, [AXValueCreate(.cfRange, &range)!, text as CFString] as CFArray, &out)
        print("METRIC web_replace err=\(error.rawValue) out=\(String(describing: out)) value=\(try await stage.webValue(expecting: text))")
        try await stage.run("reset")
        let set = AXUIElementSetAttributeValue(e, "AXValue" as CFString, text as CFString)
        print("METRIC web_setvalue err=\(set.rawValue) value=\(try await stage.webValue(expecting: text))")
        // One event per character, and quotes on their own.
        for pieces in [text.map { String($0) }, ["say ", "\"", "hi", "\"", " now"], [text]] {
            try await stage.run("reset")
            for piece in pieces { #expect(try await desktop.attempt { _ in .type(piece) } == nil) }
            print("METRIC web_pieces_\(pieces.count) \(try await stage.webValue(expecting: text))")
        }
    }

    @Test func scrollArea() async throws {
        let stage = try await Stage("controls", in: MacDesktop()), s = try await MacDesktop().observe(.elements)
        let p = try s.center("Page")
        var hit: AXUIElement?
        AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit)
        for e in hit.map({ Array($0.ancestors.prefix(3)) }) ?? [] { print("METRIC scroll_area \(AXTree.copy(e, "AXRole") as? String ?? "") actions=\(Self.actions(e)) bar=\(AXTree.element(e, "AXVerticalScrollBar") != nil)") }
        _ = stage
    }
}
}
