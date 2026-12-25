import Foundation
import OpenDiveCore

/// What `desktop.py` answers to `/observe`.
struct Observation: Decodable, Sendable {
    struct Element: Decodable, Sendable {
        var role: String, subrole: String, label: String, value: String?, frame: [Double]?, parent: Int?, hints: [String]
        var enabled: Bool, focused: Bool, secure: Bool, selected: Bool
        /// "above", "below": a list or page goes on there.
        var more: [String]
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
        s.moreAbove = Set(elements.indices.filter { elements[$0].more.contains("above") })
        s.moreBelow = Set(elements.indices.filter { elements[$0].more.contains("below") })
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
    /// A target and what must still be true of it. `Proof` decides which facts matter; the helper only checks them.
    struct Spot: Encodable, Sendable {
        struct Fact: Encodable, Sendable {
            var element: Int, role: String, label: String
            /// Left out where they do not matter: what stands beside the target may be disabled or have moved a little.
            var secure: Bool?, enabled: Bool?, frame: [Double]?
        }
        var point: [Double]?
        /// What the target is, or what was at the point. Nil for an empty spot, which has to be empty still.
        var element: Int?
        var facts: [Fact] = []
        /// Scrolling moves what is under the pointer, so there it may be anything.
        var anything: Bool?

        init(_ target: Target, in snapshot: Snapshot, anything: Bool = false) throws {
            let e: UIElement?
            switch target {
            case .point(let p):
                point = [p.x, p.y]
                if anything { self.anything = true; return }
                e = snapshot.element(at: p)
            case .element(let id):
                guard let known = snapshot.element(id) else { throw DriverError.staleElement(id) }
                e = known
            }
            guard let e else { return }
            element = e.id.index
            let reusesPlace = point != nil
            facts = snapshot.proof(of: e, byPoint: reusesPlace).brief.facts.enumerated().map { n, fact in
                let look = fact.look, isTarget = n == 0
                return Fact(element: fact.id.index, role: look.role, label: look.label, secure: isTarget ? look.isSecure : nil, enabled: isTarget ? true : nil,
                            frame: isTarget && reusesPlace ? look.frame.map { [$0.minX, $0.minY, $0.size.width, $0.size.height] } : nil)
            }
        }
    }

    var round = 0, generation = 0
    var action: String
    var target: Spot?, to: Spot?
    /// Which element had the keyboard focus, for actions that go wherever it is. -1 for none.
    var focus: Int?
    var button: Int?, count: Int?, press: Bool?
    var modifiers: [String]?
    var dx: Double?, dy: Double?
    var text: String?, key: String?

    init?(_ action: Action, in snapshot: Snapshot) throws {
        func spot(_ t: Target, anything: Bool = false) throws -> Spot { try Spot(t, in: snapshot, anything: anything) }
        let focused = snapshot.elements.first(where: \.isFocused)?.id.index ?? -1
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
        case .scroll(let t, let dx, let dy): (self.action, target, self.dx, self.dy) = ("scroll", try spot(t, anything: true), dx, dy)
        case .type(let text, let t):
            (self.action, self.text, target) = ("type", text, try t.map { try spot($0) })
            if t == nil { focus = focused }
        case .setValue(let id, let text): (self.action, self.text, target) = ("setvalue", text, try spot(.element(id)))
        case .key(let key, let modifiers):
            self.action = "key"
            focus = focused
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
