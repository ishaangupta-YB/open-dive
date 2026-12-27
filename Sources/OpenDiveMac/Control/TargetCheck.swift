import AppKit
import ApplicationServices
import OpenDiveCore

/// Looks at the live screen right before every event and every accessibility action, because it can change in
/// between. Whether what it finds is still the same control is for `Proof` to say.
struct TargetCheck {
    let app: AppInfo
    /// False in scoped mode, where the person may be using another app meanwhile. Nothing is sent to the
    /// session there, so nothing can land in that other app.
    let mustBeInFront: Bool
    /// Nil on a canvas, where only the app and the window can be checked.
    var proof: Proof?
    /// Where to look for each fact of the proof.
    var handles: [ElementID: AXUIElement] = [:]
    var point: Point<ScreenSpace>?

    var element: AXUIElement? { proof.flatMap { handles[$0.target.id] } }
    var role: String { proof?.target.look.role ?? "" }
    var frame: Rect<ScreenSpace>? { proof?.target.look.frame }

    /// The menu an entry of an open menu leads to. The menu bar's own entries are pressed.
    var submenu: AXUIElement? {
        guard role == "MenuItem", let element else { return nil }
        return (AXTree.copy(element, "AXChildren") as? [AXUIElement])?.first { AXTree.copy($0, "AXRole") as? String == "AXMenu" }
    }

    /// Whatever has the keyboard focus in the app now. No element when the app does not say, as on a canvas.
    static func focused(in app: AppInfo, mustBeInFront: Bool) -> TargetCheck {
        var check = TargetCheck(app: app, mustBeInFront: mustBeInFront)
        if let now = AXTree.element(AXUIElementCreateApplication(app.processID), "AXFocusedUIElement").flatMap(AXTree.live) {
            let proof = Proof(of: Look(now))
            (check.proof, check.handles) = (proof, [proof.target.id: now.handle.ref])
        }
        return check
    }

    /// The app and the window are still in front.
    func inFront() throws {
        guard mustBeInFront else { return }
        let front = Perception.front()
        guard let front, front.processID == app.processID else {
            throw DriverError.targetChanged("\(front.map { Self.name(of: $0.processID) } ?? "nothing") is in front instead of \(app.name)")
        }
        guard front.windowID == app.windowID || front.windowID == 0 || app.windowID == 0 else { throw DriverError.targetChanged("another window is in front") }
    }

    /// The element still exists and says it is the same thing. `inPlace` also wants it where it was, which
    /// matters when a coordinate is about to be used.
    func unchanged(inPlace: Bool = false) throws {
        guard let proof, let failure = proof.failure(inPlace: inPlace, looking: { handles[$0].flatMap(AXTree.live).map(Look.init) }) else { return }
        switch failure {
        case .gone:
            try Self.refuseUnlessAllowed(app)
            throw DriverError.targetChanged("it is gone, or \(app.name) is not answering")
        // The person's own business, whatever the policy said.
        case .secure: throw DriverError.secureInputActive
        default: throw DriverError.targetChanged("\(failure)")
        }
    }

    /// A click at `point` would reach the element, not something on top of it.
    /// `sameWindow` accepts anything in the window the element is in, for a press that needs no coordinate.
    func uncovered(sameWindow: Bool = false) throws {
        guard mustBeInFront, let point else { return }
        // Our bar steps aside when it hears where the agent goes, a few hundredths of a second later.
        let place = CGPoint(x: point.x, y: point.y)
        for _ in 0..<40 where OwnWindows.shared.contain(place) { usleep(5_000) }
        guard !OwnWindows.shared.contain(place) else { throw DriverError.targetChanged("it is covered by a window of \(Brand.name)") }
        var hit: AXUIElement?
        let error = AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit)
        guard error == .success, let hit else {
            // Some apps, LibreOffice for one, never say. That a window of theirs is on top there is then all that can be known,
            // and enough: what the element is and where, `unchanged` has asked.
            if error != .cannotComplete, Self.topWindow(at: point)?.processID == app.processID { return }
            // Not the same as being covered: the app there may just not have answered.
            throw DriverError.targetChanged("macOS did not say what is at \(Int(point.x)),\(Int(point.y)) (error \(error.rawValue)); the window on top there is \(Self.topWindow(at: point).map { Self.describe($0, of: $0.processID) } ?? "unknown")")
        }
        guard hit.processID == app.processID else { throw DriverError.targetChanged("it is covered by \(Self.window(of: hit, at: point))") }
        guard let element, !CFEqual(hit, element), !hit.isInside(element), !element.isInside(hit) else { return }
        if Self.isCaption(hit, of: element) { return }
        if sameWindow, let a = AXTree.element(hit, "AXWindow"), let b = AXTree.element(element, "AXWindow"), CFEqual(a, b) { return }
        let other = AXTree.live(hit)
        throw DriverError.targetChanged("it is covered by another \(other?.role ?? "element") of \(app.name)\(other?.frame.map { " at \(Self.text($0))" } ?? "")")
    }

    /// Safari draws its address, and the hint before there is one, as a text of its own over the field, and the click goes to the
    /// field all the same. Only words in the very same group and inside the field's edges, and never in a page, which can lay
    /// anything over anything.
    private static func isCaption(_ hit: AXUIElement, of field: AXUIElement) -> Bool {
        guard AXTree.copy(hit, "AXRole") as? String == "AXStaticText", AXTree.copy(field, "AXRole") as? String == "AXTextField",
              let a = AXTree.element(hit, "AXParent"), let b = AXTree.element(field, "AXParent"), CFEqual(a, b),
              let words = AXTree.frame(of: hit), let edges = AXTree.frame(of: field), !field.isInWebPage else { return false }
        return words.minX >= edges.minX - 4 && words.maxX <= edges.maxX + 4 && words.minY >= edges.minY - 4 && words.maxY <= edges.maxY + 4
    }

    // MARK: Saying what is in the way

    private static func window(of hit: AXUIElement, at point: Point<ScreenSpace>) -> String {
        let pid = hit.processID
        // Notifications are drawn in a window as large as the screen, so only the thing itself says what is really covered.
        if NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.notificationcenterui", let banner = hit.ancestors.first(where: { AXTree.copy($0, "AXSubrole") as? String != nil }).flatMap(AXTree.frame) {
            return "a notification at \(text(banner)); it may go by itself, or the window can be moved"
        }
        return describe(WindowServer.windows().first { $0.processID == pid && $0.frame.contains(point) }, of: pid)
    }

    /// Without the Dock, the menu bar and notifications, whose sheets are as large as the screen and mostly empty, and
    /// without our own overlay, which lets clicks through.
    private static func topWindow(at point: Point<ScreenSpace>) -> ScreenWindow? {
        WindowServer.windows().first { $0.frame.contains(point) && $0.layer >= 0 && !(9...25).contains($0.layer) && !$0.isWindowServers && $0.processID != getpid() }
    }

    private static func describe(_ window: ScreenWindow?, of pid: pid_t) -> String {
        let name = name(of: pid)
        return window.map { "\(name), window at \(text($0.frame))\($0.layer == 0 ? "" : ", layer \($0.layer)")" } ?? name
    }

    private static func text(_ r: Rect<ScreenSpace>) -> String { "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.size.width))x\(Int(r.size.height))" }

    /// This reaches the model, so apps that hold secrets stay unnamed, and a name is cleaned like any text from outside.
    private static func name(of pid: pid_t) -> String {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return "process \(pid)" }
        guard !(app.bundleIdentifier.map(Exclusions.contains) ?? false) else { return "a private app" }
        return ScreenText.clean(app.localizedName ?? app.bundleIdentifier ?? "process \(pid)", limit: 60)
    }

    /// macOS can name something else for a moment, the window instead of a button after a menu has closed, or another
    /// field while a page works. So ask again for a little before giving up. All of it is asked anew each time, and
    /// nothing is sent until every answer is right.
    private func patiently(_ check: () throws -> Void) throws {
        for wait in [5, 10, 20] as [UInt32] {
            do { return try check() } catch DriverError.targetChanged { usleep(wait * 1000) }
        }
        try check()
    }

    func readyToClick() throws {
        try patiently {
            try inFront()
            try unchanged(inPlace: true)
            try uncovered()
        }
    }

    /// What the element is comes last: a press reaches that element whatever is drawn over it, so this is
    /// the answer that must be as fresh as possible.
    func readyToPress() throws {
        try patiently {
            try inFront()
            try uncovered(sameWindow: true)
            try unchanged()
        }
    }

    /// What is under the pointer changes while scrolling, so only the window counts.
    func readyToScroll() throws {
        try patiently {
            try inFront()
            try uncovered(sameWindow: true)
        }
    }

    /// Keys go to whatever has the focus, so that must still be this element.
    func readyToType() throws {
        try patiently {
            try inFront()
            guard let element else { return }
            guard let focused = AXTree.element(AXUIElementCreateApplication(app.processID), "AXFocusedUIElement"), Self.isSame(focused, element) else {
                throw DriverError.targetChanged("the focus moved")
            }
            try unchanged()
        }
    }

    /// Some apps, LibreOffice for one, make a new object for the same control at every question. Then it has to be the same
    /// kind with the same name in exactly the same place. A password field is never taken for another one.
    static func isSame(_ a: AXUIElement, _ b: AXUIElement) -> Bool {
        if CFEqual(a, b) { return true }
        guard let x = AXTree.live(a), let y = AXTree.live(b), let place = x.frame, !place.size.isEmpty else { return false }
        return x.role == y.role && x.subrole == y.subrole && x.label == y.label && place == y.frame && !x.isSecure && !y.isSecure
    }

    /// In scoped mode every question to an app that was not chosen fails the same way.
    static func refuseUnlessAllowed(_ app: AppInfo) throws {
        var role: CFTypeRef?
        try refuse(AXUIElementCopyAttributeValue(AXUIElementCreateApplication(app.processID), "AXRole" as CFString, &role), app)
    }

    /// Turns an accessibility error into what it means for the action. `cannotComplete` is not among them: the
    /// app was busy, for example showing a dialog, and may well have done it. It must not be asked again.
    static func refuse(_ error: AXError, _ app: AppInfo) throws {
        switch error {
        case .apiDisabled: throw DriverError.appNotAllowed(app.name)
        case .invalidUIElement: throw DriverError.targetChanged("it is gone")
        default: break
        }
    }
}

extension Look {
    init(_ e: LiveElement) { self.init(role: e.role, label: e.label, frame: e.frame, isEnabled: e.isEnabled, isSecure: e.isSecure) }
}

extension AXUIElement {
    var processID: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(self, &pid)
        return pid
    }

    /// Itself first, then what it is in. Bounded, because broken apps have loops.
    var ancestors: some Sequence<AXUIElement> { sequence(first: self) { AXTree.element($0, "AXParent") }.prefix(40) }

    func isInside(_ other: AXUIElement) -> Bool { ancestors.contains { CFEqual($0, other) } }

    var isInWebPage: Bool { ancestors.contains { AXTree.copy($0, "AXRole") as? String == "AXWebArea" } }

    func canSet(_ attribute: String) -> Bool {
        var yes = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(self, attribute as CFString, &yes) == .success && yes.boolValue
    }
}
