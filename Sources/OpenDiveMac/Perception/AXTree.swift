import ApplicationServices
import OpenDiveCore

/// AXUIElement is an immutable reference to an object in another process and is safe to share.
struct AXHandle: @unchecked Sendable { let ref: AXUIElement }

/// Reads an app's accessibility tree. One round trip per node instead of one per attribute, which
/// measured three times faster (research/spikes.md).
enum AXTree {
    private static let batch = ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXPosition", "AXSize", "AXEnabled",
                                "AXFocused", "AXChildren", "AXURL"]
    private static let valued: Set<String> = ["TextField", "TextArea", "ComboBox", "StaticText", "CheckBox", "RadioButton",
                                              "PopUpButton", "Slider", "SearchField", "Incrementor"]
    private static let structural: Set<String> = ["Group", "ScrollArea", "SplitGroup", "Unknown", "LayoutArea", "LayoutItem", "Window",
                                                  "ScrollBar", "ValueIndicator", "Splitter", "List", "Row", "Cell", "Column", "Table", "Outline", "WebArea"]

    struct Result { var elements: [UIElement]; var handles: [AXHandle]; var url: String? }

    static func read(_ root: AXUIElement, generation: Int, limit: Int = 1500) throws -> Result {
        var out = Result(elements: [], handles: [], url: nil)
        var queue: [(AXUIElement, Int?)] = [(root, nil)], next = 0
        while next < queue.count, next < limit {
            if next % 32 == 0 { try Task.checkCancellation() }
            let (node, parent) = queue[next]
            next += 1
            var raw: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(node, batch as CFArray, [], &raw) == .success, let v = raw as? [AnyObject],
                  v.count == batch.count else { continue }
            let role = (v[0] as? String ?? "Unknown").replacingOccurrences(of: "AX", with: "", options: .anchored)
            let subrole = v[1] as? String ?? ""
            let isSecure = subrole == "AXSecureTextField"
            var label = [v[2], v[3]].compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
            // The value of a secure field is never even requested.
            var value = valued.contains(role) && !isSecure ? text(copy(node, "AXValue")) : nil
            if role == "StaticText", label.isEmpty { label = value ?? ""; value = nil }
            if label.isEmpty, !structural.contains(role) { label = copy(node, "AXPlaceholderValue") as? String ?? "" }
            if role == "WebArea", out.url == nil { out.url = (v[9] as? URL)?.absoluteString }

            var me = parent
            let focused = v[7] as? Bool ?? false
            if !structural.contains(role) || !label.isEmpty || focused {
                me = out.elements.count
                out.elements.append(UIElement(id: ElementID(generation: generation, index: out.elements.count), parent: parent, role: role,
                                              label: label, value: value, frame: frame(position: v[4], size: v[5]),
                                              isEnabled: v[6] as? Bool ?? true, isFocused: focused, isSecure: isSecure))
                out.handles.append(AXHandle(ref: node))
            }
            for child in v[8] as? [AXUIElement] ?? [] { queue.append((child, me)) }
        }
        return out
    }

    static func copy(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    static func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = copy(e, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    private static func text(_ v: CFTypeRef?) -> String? {
        switch v {
        case let s as String: s
        case let n as NSNumber: n.stringValue
        default: nil
        }
    }

    private static func frame(position: AnyObject, size: AnyObject) -> Rect<ScreenSpace>? {
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
        return Rect(x: p.x, y: p.y, width: s.width, height: s.height)
    }
}
