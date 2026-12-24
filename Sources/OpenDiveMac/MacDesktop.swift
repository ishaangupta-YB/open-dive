import AppKit
import ApplicationServices
import OpenDiveCore

/// Drives the Mac: accessibility first, synthetic input when that is not possible. Seeing is done by
/// `Perception`; this decides how to act and proves the target is still there.
///
/// | | full access | scoped access (macOS 27.3) |
/// |---|---|---|
/// | press, set a value | accessibility | accessibility |
/// | text | accessibility in native fields, else keys to the app | the same |
/// | keys | to the app; the system's own shortcuts to the session | to the app |
/// | click, hover, drag | mouse events | refused |
/// | scroll | mouse events | scroll bars, through accessibility |
public actor MacDesktop: DesktopDriver {
    private let queue = DispatchSerialQueue(label: "control", qos: .userInteractive)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    nonisolated let input = InputPoster()
    private nonisolated let perception: Perception
    private let excluded: Set<String>
    private let access: @Sendable () -> ControlAccess

    /// `excluded` apps are never read, captured or controlled, in addition to those that hold secrets.
    public init(excluded: Set<String> = []) { self.init(excluded: excluded) { Permissions.accessibility } }

    init(excluded: Set<String> = [], access: @escaping @Sendable () -> ControlAccess) {
        self.excluded = excluded
        self.access = access
        perception = Perception(excluded: excluded)
    }

    /// Outside the actor on purpose: it must work while an accessibility call is stuck.
    public nonisolated func releaseAll() async {
        input.releaseAll()
        perception.release()
    }

    public nonisolated func observe(_ detail: ObservationDetail) async throws -> Snapshot { try await perception.observe(detail) }
    public nonisolated func fingerprint() async throws -> Fingerprint? { try await perception.fingerprint() }

    public func perform(_ action: Action, in snapshot: Snapshot) async throws {
        try Task.checkCancellation()
        try await input.inRound {
            switch action {
            case .wait(let ms): try await Task.sleep(for: .milliseconds(min(max(ms, 0), 10_000)))
            case .openApp(let name): try await open(name)
            case .openURL(let url): try await open(url)
            default: try await act(action, in: snapshot, access: access())
            }
        }
    }

    private func act(_ action: Action, in snapshot: Snapshot, access: ControlAccess) async throws {
        guard access != .none else { throw DriverError.permissionLost("Accessibility") }
        guard !isOffLimits(snapshot.app.bundleID) else { throw DriverError.unsupported("\(snapshot.app.name) is yours to handle") }
        if access != .full { try TargetCheck.refuseUnlessAllowed(snapshot.app) }
        /// Mouse events need the whole session.
        func needFullAccess(_ what: String) throws {
            guard access == .full else { throw DriverError.unsupported("\(what) needs access to all apps; use an element that can be pressed, or the keyboard") }
        }

        switch action {
        case .click(let target, let button, let count, let modifiers):
            let check = try await self.check(target, in: snapshot, access)
            let isPlain = count == 1 && modifiers.isEmpty
            let isElement = if case .element = target { true } else { false }
            if isPlain, isElement || access != .full, try self.press(check, button) { return }
            if isPlain, access != .full, button == .left, check.element?.canSet("AXFocused") == true {
                _ = try await focus(check)
                return
            }
            try needFullAccess("a real click")
            try await input.click(at: point(check), button: CGMouseButton(button), count: count, flags: CGEventFlags(modifiers), check: check.readyToClick)
        case .hover(let target):
            try needFullAccess("hovering")
            let check = try await self.check(target, in: snapshot, access)
            try await input.move(to: point(check), check: check.readyToClick)
        case .drag(let from, let to):
            try needFullAccess("dragging")
            let a = try await self.check(from, in: snapshot, access), b = try await self.check(to, in: snapshot, access)
            try await input.drag(from: point(a), to: point(b), lift: { try a.readyToClick(); try b.unchanged(inPlace: true) }, along: a.inFront, drop: b.readyToClick)
        case .scroll(let target, let dx, let dy):
            let check = try await self.check(target, in: snapshot, access)
            if access == .full { try await input.scroll(at: point(check), dx: dx, dy: dy, check: check.readyToScroll) } else { try scrollBars(check, dx: dx, dy: dy) }
        case .type(let text, let target): try await type(text, into: target, in: snapshot, access)
        case .setValue(let id, let text): try await set(id, to: text, in: snapshot, access)
        case .key(let key, let modifiers): try await press(key, modifiers, check: try focused(in: snapshot, access), access)
        case .openApp, .openURL, .wait: break // handled above
        }
    }

    /// The policy refuses these too. The driver does not rely on that.
    func isOffLimits(_ bundleID: String) -> Bool { excluded.contains(bundleID) || Exclusions.contains(bundleID) || Places.isProtected(bundleID) }

    // MARK: Targets

    private func check(_ target: Target, in snapshot: Snapshot, _ access: ControlAccess) async throws -> TargetCheck {
        var check = TargetCheck(app: snapshot.app, mustBeInFront: access == .full)
        let element: UIElement?
        switch target {
        case .element(let id):
            check.element = try await perception.handle(id).ref
            guard let e = snapshot.element(id) else { throw DriverError.staleElement(id) }
            element = e
            check.point = e.frame.flatMap { $0.size.isEmpty ? nil : $0.center }
        case .point(let p):
            element = snapshot.element(at: p)
            if let element { check.element = try await perception.handle(element.id).ref }
            check.point = p
        }
        if let element { (check.role, check.label, check.frame) = (element.role, element.label, element.frame) }
        guard element?.isSecure != true else { throw DriverError.secureInputActive }
        if let element, snapshot.elements.count(where: { $0.role == element.role && $0.label == element.label }) > 1 {
            for other in snapshot.neighbours(of: element).prefix(8) {
                check.beside.append(.init(element: try await perception.handle(other.id).ref, role: other.role, label: other.label))
            }
        }
        return check
    }

    private func point(_ check: TargetCheck) throws -> CGPoint {
        guard let p = check.point else { throw DriverError.noSuchTarget }
        return CGPoint(x: p.x, y: p.y)
    }

    /// What has the keyboard focus, which must be what had it in the snapshot.
    private func focused(in snapshot: Snapshot, _ access: ControlAccess) throws -> TargetCheck {
        let expected = snapshot.elements.first(where: \.isFocused)
        let now = TargetCheck.focused(in: snapshot.app, mustBeInFront: access == .full)
        if let expected, now.role != expected.role || now.label != expected.label { throw DriverError.targetChanged("the focus moved") }
        return now
    }

    // MARK: Pressing

    /// False when the element has no such action, so that a real click can be used instead. Never both.
    private func press(_ check: TargetCheck, _ button: MouseButton) throws -> Bool {
        let action = button == .left ? "AXPress" : "AXShowMenu"
        // With full access a real right click is what the app expects.
        guard let element = check.element, button == .left || button == .right && !check.mustBeInFront else { return false }
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success, (names as? [String])?.contains(action) == true else { return false }
        try check.readyToPress()
        let error = try input.effect { AXUIElementPerformAction(element, action as CFString) }
        switch error {
        case .success, .cannotComplete: return true
        case .actionUnsupported, .notImplemented: return false
        default:
            try TargetCheck.refuse(error, check.app)
            throw DriverError.unsupported("the press failed and may have done something; look again")
        }
    }

    private func press(_ key: Key, _ modifiers: Modifiers, check: TargetCheck, _ access: ControlAccess) async throws {
        // The switcher waits for ⌘ to be let go, and which app comes next is anyone's guess.
        guard key != .tab || !modifiers.contains(.command) else { throw DriverError.unsupported("open the app by name instead of switching with the keyboard") }
        guard let stroke = await KeyboardLayout.stroke(for: key, modifiers: modifiers) else {
            guard case .character(let c) = key, modifiers.isEmpty else { throw DriverError.unsupported("this keyboard has no key for \(key.name)") }
            return try input.text(String(c), to: .process(check.app.processID), check: check.readyToType)
        }
        let isGlobal = access == .full ? await KeyboardLayout.isSystemShortcut(stroke) : false
        try input.key(stroke, to: isGlobal ? .session : .process(check.app.processID), check: check.readyToType)
    }

    // MARK: Text

    private func type(_ text: String, into target: Target?, in snapshot: Snapshot, _ access: ControlAccess) async throws {
        var check = if let target { try await focus(self.check(target, in: snapshot, access)) } else { try focused(in: snapshot, access) }
        var native = check.element.map(Self.takesText) ?? false
        // A line break in a text area is text. In a one-line field it submits, so it has to be the key.
        let keepsBreaks = native && check.role == "TextArea"
        let fitsOneField = keepsBreaks || !text.contains { $0.isNewline || $0 == "\t" }
        // Long text goes in larger pieces, about forty, so that it takes a second or so and can still be stopped.
        let units = TypingUnit.split(text, limit: native && fitsOneField ? max(16, text.utf16.count / 40) : 16, keepsBreaks: keepsBreaks)
        for unit in units {
            switch unit {
            case .text(let s):
                if native, let field = check.element {
                    try check.readyToType()
                    try InputPoster.refuseSecureInput()
                    let error = try input.effect { AXUIElementSetAttributeValue(field, "AXSelectedText" as CFString, s as CFString) }
                    guard error == .success else {
                        try TargetCheck.refuse(error, check.app)
                        // Typing it again could enter it twice.
                        throw DriverError.unsupported("some of the text may be missing; look at the field before going on")
                    }
                } else { try input.text(s, to: .process(check.app.processID), check: check.readyToType) }
            case .key(let key):
                try await press(key, [], check: check, access)
                // Return and Tab may move on to another field, where the rest belongs.
                try await Task.sleep(for: .milliseconds(40))
                check = TargetCheck.focused(in: check.app, mustBeInFront: check.mustBeInFront)
                native = check.element.map(Self.takesText) ?? false
            }
            // What has been posted cannot be taken back, so never get far ahead of the app.
            try await Task.sleep(for: .milliseconds(8))
        }
    }

    /// Gives the target the keyboard focus and returns a check for whatever has it then.
    private func focus(_ check: TargetCheck) async throws -> TargetCheck {
        /// `within` because a field inside a combo box or a web editor takes the focus for the element around it.
        func focused(within: Bool = true) -> TargetCheck? {
            let now = TargetCheck.focused(in: check.app, mustBeInFront: check.mustBeInFront)
            guard let element = now.element, let wanted = check.element else { return nil }
            return CFEqual(wanted, element) || within && element.isInside(wanted) ? now : nil
        }
        if let now = focused(within: false) { return now }
        if let element = check.element, element.canSet("AXFocused") {
            try check.readyToPress()
            _ = try input.effect { AXUIElementSetAttributeValue(element, "AXFocused" as CFString, true as CFBoolean) }
            if let now = focused() { return now }
        }
        guard check.mustBeInFront else { throw DriverError.unsupported("this element does not take text") }
        try await input.click(at: point(check), button: .left, count: 1, flags: [], check: check.readyToClick)
        for _ in 0..<25 {
            try await Task.sleep(for: .milliseconds(10))
            if let now = focused() { return now }
        }
        // A canvas reports no focus at all; typing there still checks the app and the window.
        guard check.element == nil else { throw DriverError.unsupported("this element does not take text") }
        return check
    }

    /// Native text fields take text through accessibility: exact, not auto-corrected, only ever into that field, and
    /// done when the call returns. Web pages claim the same and drop it, so they get keys.
    private static func takesText(_ e: AXUIElement) -> Bool {
        guard e.canSet("AXSelectedText") else { return false }
        return !e.ancestors.contains { AXTree.copy($0, "AXRole") as? String == "AXWebArea" }
    }

    private func set(_ id: ElementID, to text: String, in snapshot: Snapshot, _ access: ControlAccess) async throws {
        let check = try await self.check(.element(id), in: snapshot, access)
        guard let element = check.element else { throw DriverError.noSuchTarget }
        if element.canSet("AXSelectedText"), !Self.takesText(element) {
            // A web field: replace the text the way a person would.
            let field = try await focus(check)
            try await press(.character("a"), .command, check: field, access)
            guard !text.isEmpty else { return try await press(.delete, [], check: field, access) }
            return try await type(text, into: .element(id), in: snapshot, access)
        }
        let value: CFTypeRef = if AXTree.copy(element, "AXValue") is NSNumber, let n = Double(text) { n as CFNumber } else { text as CFString }
        try check.readyToPress()
        let error = try input.effect { AXUIElementSetAttributeValue(element, "AXValue" as CFString, value) }
        guard error != .success, error != .cannotComplete else { return }
        try TargetCheck.refuse(error, check.app)
        throw DriverError.unsupported("this field cannot be set directly")
    }

    // MARK: Scrolling without the mouse

    private func scrollBars(_ check: TargetCheck, dx: Double, dy: Double) throws {
        guard let area = check.element?.ancestors.first(where: { AXTree.copy($0, "AXRole") as? String == "AXScrollArea" }) else {
            throw DriverError.unsupported("there is nothing to scroll there")
        }
        for (name, distance, side) in [("AXVerticalScrollBar", dy, \Size.height), ("AXHorizontalScrollBar", dx, \Size.width)] where distance != 0 {
            guard let bar = AXTree.element(area, name), let now = AXTree.copy(bar, "AXValue") as? Double, let view = AXTree.live(area)?.frame,
                  let content = (AXTree.copy(area, "AXContents") as? [AXUIElement])?.first.flatMap({ AXTree.live($0)?.frame }) else { continue }
            let hidden = content.size[keyPath: side] - view.size[keyPath: side]
            guard hidden > 0 else { continue }
            try check.unchanged()
            let value = min(1, max(0, now + distance / hidden))
            try TargetCheck.refuse(input.effect { AXUIElementSetAttributeValue(bar, "AXValue" as CFString, value as CFNumber) }, check.app)
        }
    }
}

extension CGMouseButton {
    init(_ b: MouseButton) { self = switch b { case .left: .left; case .right: .right; case .middle: .center } }
}
