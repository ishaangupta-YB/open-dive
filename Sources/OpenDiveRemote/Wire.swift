import Foundation
import OpenDiveCore

/// What `desktop.py` answers to `/observe`.
struct Observation: Decodable, Sendable {
    struct Element: Decodable, Sendable {
        var role: String, subrole: String, label: String, value: String?, frame: [Double]?, parent: Int?, hints: [String]
        var enabled: Bool, focused: Bool, secure: Bool, selected: Bool
    }
    var generation: Int, title: String, url: String?, size: [Double], pid: Int32, partial: Bool
    var elements: [Element]
    var fingerprint: [UInt8]?
    var image: String?
    var ms: [String: Double]

    var area: Rect<ScreenSpace> { Rect(x: 0, y: 0, width: size[0], height: size[1]) }
    var print: Fingerprint? { fingerprint.flatMap { Fingerprint(area: area, columns: 64, rows: 48, cells: $0) } }

    func snapshot(image wanted: Size?) throws -> Snapshot {
        let app = AppInfo(bundleID: "org.chromium.Chromium", name: "Chromium", windowTitle: title, url: url, processID: pid, windowID: 1)
        var s = Snapshot(generation: generation, app: app, elements: elements.enumerated().map { i, e in
            UIElement(id: ElementID(generation: generation, index: i), parent: e.parent, role: e.role, subrole: e.subrole, label: e.label, hints: e.hints,
                      value: e.value, frame: e.frame.map { Rect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) },
                      isEnabled: e.enabled, isFocused: e.focused, isSecure: e.secure, isSelected: e.selected)
        }, isSecureInputActive: elements.contains { $0.secure && $0.focused }, isPartial: partial)
        guard let wanted else { return s }
        if let data = image.flatMap({ Data(base64Encoded: $0) }), let viewport = Viewport(screen: area, image: wanted) {
            s.screenshot = Screenshot(data: data, mimeType: "image/jpeg", viewport: viewport)
        } else {
            s.notes.append("the screenshot is withheld because a password field could not be located")
        }
        return s
    }
}

/// What `/perform` takes. Nil when there is nothing to send.
struct Order: Encodable, Sendable {
    struct Spot: Encodable, Sendable { var element: Int?, point: [Double]? }

    var round = 0, generation = 0
    var action: String
    var target: Spot?, to: Spot?
    var button: Int?, count: Int?, press: Bool?
    var modifiers: [String]?
    var dx: Double?, dy: Double?
    var text: String?, key: String?

    init?(_ action: Action, in snapshot: Snapshot) throws {
        func spot(_ t: Target) throws -> Spot {
            switch t {
            case .point(let p): return Spot(point: [p.x, p.y])
            case .element(let id):
                guard id.generation == snapshot.generation else { throw DriverError.staleElement(id) }
                return Spot(element: id.index)
            }
        }
        switch action {
        case .click(let t, let button, let count, let modifiers):
            self.action = "click"
            target = try spot(t)
            self.button = switch button { case .left: 1; case .middle: 2; case .right: 3 }
            self.count = min(max(count, 1), 3)
            self.modifiers = LinuxKeys.names(modifiers)
            press = t.element != nil && button == .left && count == 1 && modifiers.isEmpty
        case .hover(let t): (self.action, target) = ("hover", try spot(t))
        case .drag(let a, let b): (self.action, target, to) = ("drag", try spot(a), try spot(b))
        case .scroll(let t, let dx, let dy): (self.action, target, self.dx, self.dy) = ("scroll", try spot(t), dx, dy)
        case .type(let text, let t): (self.action, self.text, target) = ("type", text, try t.map(spot))
        case .setValue(let id, let text): (self.action, self.text, target) = ("setvalue", text, try spot(.element(id)))
        case .key(let key, let modifiers):
            self.action = "key"
            (self.key, self.modifiers) = try LinuxKeys.translate(key, modifiers)
        case .openApp(let name):
            guard ["chromium", "browser"].contains(name.lowercased()) else { throw DriverError.appNotFound(name) }
            return nil
        case .openURL: throw DriverError.unsupported("this desktop shows only the page it was opened with")
        case .wait: return nil
        }
    }

    /// Typing is paced, so long text takes a while.
    var timeout: Double { 20 + Double(text?.count ?? 0) * 0.02 }
}

/// Mac shortcuts become the ones that do the same thing in a Linux text field.
enum LinuxKeys {
    static func names(_ m: Modifiers) -> [String] {
        var out: [String] = []
        if !m.isDisjoint(with: [.command, .control]) { out.append("control") }
        if m.contains(.shift) { out.append("shift") }
        if m.contains(.option) { out.append("option") }
        return out
    }

    static func translate(_ key: Key, _ m: Modifiers) throws -> (String, [String]) {
        let shift = m.intersection(.shift)
        // They would close the page or leave it, and a kiosk has nothing to go back to.
        if !m.isDisjoint(with: [.command, .control]), [.character("w"), .character("q"), .character("t"), .character("n")].contains(key) {
            throw DriverError.unsupported("that shortcut is off on this desktop")
        }
        if m.contains(.command) {
            switch key {
            case .left: return ("home", names(shift))
            case .right: return ("end", names(shift))
            case .up: return ("home", names(shift.union(.control)))
            case .down: return ("end", names(shift.union(.control)))
            default: break
            }
        }
        // Option moves by word, while Alt with an arrow leaves the page.
        if m.contains(.option), [.left, .right, .delete].contains(key) { return (key.name, names(shift.union(.control))) }
        return (key.name, names(m))
    }
}
