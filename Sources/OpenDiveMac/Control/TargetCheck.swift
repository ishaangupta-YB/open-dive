import ApplicationServices
import OpenDiveCore

/// The proof that a target is still the one the decision was about. Renewed right before every event and
/// every accessibility action, because the screen can change in between.
struct TargetCheck {
    let app: AppInfo
    /// False in scoped mode, where the person may be using another app meanwhile. Nothing is sent to the
    /// session there, so nothing can land in that other app.
    let mustBeInFront: Bool
    /// Nil on a canvas, where only the app and the window can be checked.
    var element: AXUIElement?
    var role = "", label = "", frame: Rect<ScreenSpace>?
    var point: Point<ScreenSpace>?
    /// What stands next to one of several look-alikes. Lists reuse the same button for another row, and then
    /// only its neighbours tell the difference.
    struct Neighbour { var element: AXUIElement, role: String, label: String }
    var beside: [Neighbour] = []

    /// Whatever has the keyboard focus in the app now. No element when the app does not say, as on a canvas.
    static func focused(in app: AppInfo, mustBeInFront: Bool) -> TargetCheck {
        var check = TargetCheck(app: app, mustBeInFront: mustBeInFront)
        if let now = AXTree.element(AXUIElementCreateApplication(app.processID), "AXFocusedUIElement").flatMap(AXTree.live) {
            (check.element, check.role, check.label, check.frame) = (now.handle.ref, now.role, now.label, now.frame)
        }
        return check
    }

    /// The app and the window are still in front.
    func inFront() throws {
        guard mustBeInFront else { return }
        guard let front = Perception.front(), front.processID == app.processID else { throw DriverError.targetChanged("\(app.name) is no longer in front") }
        guard front.windowID == app.windowID || front.windowID == 0 || app.windowID == 0 else { throw DriverError.targetChanged("another window is in front") }
    }

    /// The element still exists and says it is the same thing. `inPlace` also wants it where it was, which
    /// matters when a coordinate is about to be used.
    func unchanged(inPlace: Bool = false) throws {
        guard let element else { return }
        guard let now = AXTree.live(element) else {
            try Self.refuseUnlessAllowed(app)
            throw DriverError.targetChanged("it is gone, or \(app.name) is not answering")
        }
        // The person's own business, whatever the policy said.
        guard !now.isSecure else { throw DriverError.secureInputActive }
        guard now.role == role, now.label == label else { throw DriverError.targetChanged("it is now another \(now.role)") }
        guard now.isEnabled else { throw DriverError.targetChanged("it is disabled") }
        guard !inPlace || isStill(now.frame) else { throw DriverError.targetChanged("it moved") }
        for other in beside {
            guard let there = AXTree.live(other.element), there.role == other.role, there.label == other.label else {
                throw DriverError.targetChanged("the same control now belongs to something else")
            }
        }
    }

    private func isStill(_ now: Rect<ScreenSpace>?) -> Bool {
        guard let now, let frame else { return false }
        return now.isClose(to: frame)
    }

    /// A click at `point` would reach the element, not something on top of it.
    /// `sameWindow` accepts anything in the window the element is in, for a press that needs no coordinate.
    func uncovered(sameWindow: Bool = false) throws {
        guard mustBeInFront, let point else { return }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit) == .success, let hit,
              hit.processID == app.processID else { throw DriverError.targetChanged("something else covers it") }
        guard let element, !CFEqual(hit, element), !hit.isInside(element), !element.isInside(hit) else { return }
        if sameWindow, let a = AXTree.element(hit, "AXWindow"), let b = AXTree.element(element, "AXWindow"), CFEqual(a, b) { return }
        throw DriverError.targetChanged("something else covers it")
    }

    func readyToClick() throws {
        try inFront()
        try unchanged(inPlace: true)
        try uncovered()
    }

    /// What the element is comes last: a press reaches that element whatever is drawn over it, so this is
    /// the answer that must be as fresh as possible.
    func readyToPress() throws {
        try inFront()
        try uncovered(sameWindow: true)
        try unchanged()
    }

    /// What is under the pointer changes while scrolling, so only the window counts.
    func readyToScroll() throws {
        try inFront()
        try uncovered(sameWindow: true)
    }

    /// Keys go to whatever has the focus, so that must still be this element.
    func readyToType() throws {
        try inFront()
        guard let element else { return }
        guard let focused = AXTree.element(AXUIElementCreateApplication(app.processID), "AXFocusedUIElement"), CFEqual(focused, element) else {
            throw DriverError.targetChanged("the focus moved")
        }
        try unchanged()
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
