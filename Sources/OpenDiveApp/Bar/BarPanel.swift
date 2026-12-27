import AppKit
import OpenDiveCore
import SwiftUI

/// A window that floats over every app and space, full screen too, and never makes our app the one in front.
class FloatingPanel: NSPanel {
    init(_ name: String) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 100, height: 50), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = name // for VoiceOver; it has no title bar
        // Above everything a model may draw: the overlay is one above menus.
        level = Self.level
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        (isOpaque, backgroundColor, hasShadow) = (false, .clear, true)
        (isReleasedWhenClosed, hidesOnDeactivate) = (false, false)
        canHide = false // it is there for every app, also while ours is hidden
        // A button does its work without the keyboard moving here. Only a text field takes it.
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
    }

    static let level = NSWindow.Level(NSWindow.Level.popUpMenu.rawValue + 2)
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// The keyboard goes back to the app in front, which never stopped being that. macOS has no call for it: a window
    /// has to leave the screen to let go of the keyboard. It is back before anything is drawn.
    func giveKeyboardBack() {
        guard isKeyWindow else { return }
        orderOut(nil)
        orderFrontRegardless()
    }

    /// The size of what is on it, and where it stands or is on its way to.
    var wanted = CGSize.zero
    private(set) var goal: NSRect?
    private var arrivesAt = 0.0

    /// Moves at once, since something may wait for the place to be free, but grows and shrinks softly. Not `softly` for words:
    /// nobody can read in a window that is still moving.
    func go(to frame: NSRect, softly: Bool = true) {
        guard frame != goal || frame != self.frame && !isOnItsWay else { return }
        let grows = softly && isVisible && goal.map { $0.size != frame.size && ($0.maxY == frame.maxY || $0.minY == frame.minY) } ?? false && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        goal = frame
        guard grows else {
            // Whatever is still running would carry it back.
            if isOnItsWay { NSAnimationContext.runAnimationGroup { $0.duration = 0; animator().setFrame(frame, display: true) } }
            arrivesAt = 0
            return frame.size == self.frame.size ? setFrameOrigin(frame.origin) : setFrame(frame, display: true)
        }
        arrivesAt = ProcessInfo.processInfo.systemUptime + Self.growth
        NSAnimationContext.runAnimationGroup {
            ($0.duration, $0.timingFunction) = (Self.growth, CAMediaTimingFunction(controlPoints: 0.22, 1.12, 0.36, 1))
            animator().setFrame(frame, display: true)
        }
    }
    private static let growth = 0.34
    private var isOnItsWay: Bool { ProcessInfo.processInfo.systemUptime < arrivesAt }

    /// On the screen, and not on its way off it.
    var isThere: Bool { isVisible && !isLeaving }
    private var isLeaving = false, visit = 0
    private var isStill: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Shows it. It takes keys and clicks from the first moment, and comes to rest like something with weight.
    func appear(from way: CGVector = CGVector(dx: 0, dy: 10)) {
        guard !isThere else { return orderFrontRegardless() }
        visit += 1
        if !isLeaving { alphaValue = 0 }
        if isLeaving { ignoresMouseEvents = false }
        isLeaving = false
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = isStill ? 0.1 : 0.16; animator().alphaValue = 1 }
        move(from: way, 0.92, to: .zero, 1, CASpringAnimation(perceptualDuration: 0.42, bounce: 0.22))
    }

    /// Takes it away. From the first moment on it is in nobody's way.
    func vanish(to way: CGVector = CGVector(dx: 0, dy: 8)) {
        guard isThere else { return }
        giveKeyboardBack()
        visit += 1
        (isLeaving, ignoresMouseEvents) = (true, true)
        let mine = visit
        move(from: .zero, 1, to: way, 0.95, CABasicAnimation())
        NSAnimationContext.runAnimationGroup {
            $0.duration = isStill ? 0.08 : Self.leaving
            animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.visit == mine else { return }
                self.orderOut(nil)
                (self.isLeaving, self.ignoresMouseEvents, self.alphaValue) = (false, false, 1)
                self.contentView?.layer?.removeAnimation(forKey: "move")
            }
        }
    }
    private static let leaving = 0.17

    /// The picture moves and not the window, so the window server does it alone, however busy we are. `way` is up and to the right.
    private func move(from a: CGVector, _ small: Double, to b: CGVector, _ large: Double, _ how: CABasicAnimation) {
        guard !isStill, let view = contentView, let layer = view.layer else { return }
        let size = view.bounds.size, isFlipped = layer.contentsAreFlipped()
        func at(_ way: CGVector, _ scale: Double) -> CATransform3D {
            // Around the middle, wherever AppKit has put the anchor.
            let x = size.width * (0.5 - layer.anchorPoint.x) * (1 - scale) + way.dx, y = size.height * (0.5 - layer.anchorPoint.y) * (1 - scale) + (isFlipped ? -way.dy : way.dy)
            return CATransform3DScale(CATransform3DMakeTranslation(x, y, 0), scale, scale, 1)
        }
        how.keyPath = "transform"
        (how.fromValue, how.toValue) = (at(a, small), at(b, large))
        if !(how is CASpringAnimation) { (how.duration, how.fillMode, how.isRemovedOnCompletion, how.timingFunction) = (Self.leaving, .forwards, false, CAMediaTimingFunction(name: .easeIn)) } else { how.duration = (how as? CASpringAnimation)?.settlingDuration ?? 0.4 }
        layer.add(how, forKey: "move")
    }

    /// Grows and shrinks downwards from its upper edge.
    func setSize(_ size: CGSize) {
        guard size.width > 0, size.height > 0, size != frame.size else { return }
        setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height, width: size.width, height: size.height), display: true)
    }
}

/// Buttons in a window that has not got the keyboard should not need a first click to wake it up.
final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// What both windows are drawn on: one flat colour with a line around it. Nothing shines through, so words are as easy
/// to read over a white page as over a film.
private struct OnSheet: ViewModifier {
    let radius: Double
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .foregroundStyle(.theme(.popoverForeground))
            .clipShape(shape)
            .background { shape.fill(.theme(.popover)) }
            .overlay { shape.strokeBorder(.theme(.border), lineWidth: 1).allowsHitTesting(false) }
    }
}

extension View { func onSheet(_ radius: Double = Theme.Radius.extraLarge) -> some View { modifier(OnSheet(radius: radius)) } }

/// Where the bar stands: at the top, below the menu bar and the notch, on the left, in the middle or on the right.
struct BarPosition {
    static let margin = 8.0
    /// What is free on the display, in AppKit's coordinates.
    var area: NSRect

    /// In full screen there is no menu bar, but there may be a notch.
    init(_ screen: NSScreen) {
        let f = screen.frame, v = screen.visibleFrame, top = min(v.maxY, f.maxY - screen.safeAreaInsets.top)
        area = NSRect(x: v.minX, y: v.minY, width: v.width, height: top - v.minY)
    }
    init(area: NSRect) { self.area = area }

    func frame(_ place: Preferences.BarPlace, size: CGSize) -> NSRect {
        let x = switch place {
        case .left: area.minX + Self.margin
        case .center: area.midX - size.width / 2
        case .right: area.maxX - Self.margin - size.width
        }
        return NSRect(x: x.rounded(), y: area.maxY - Self.margin - size.height, width: size.width, height: size.height)
    }

    /// The place nearest to where the person let go of it.
    func nearest(to x: Double, size: CGSize) -> Preferences.BarPlace {
        Preferences.BarPlace.allCases.min { abs(frame($0, size: size).midX - x) < abs(frame($1, size: size).midX - x) } ?? .center
    }

    /// Where the bar covers nothing at `point`: where it is, else where the person wants it, else anywhere else. On a
    /// narrow display it may cover the point everywhere, and then it stays.
    func clear(of point: NSPoint, now: Preferences.BarPlace, wanted: Preferences.BarPlace, size: CGSize) -> Preferences.BarPlace {
        ([now, wanted] + Preferences.BarPlace.allCases).first { !frame($0, size: size).insetBy(dx: -12, dy: -12).contains(point) } ?? now
    }
}

/// The free parts of the bar, by which it can be dragged. It follows the mouse and settles where it is let go.
struct DragArea: NSViewRepresentable {
    let onDrop: () -> Void
    /// Pressed and let go without moving.
    var onClick: () -> Void = {}
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) { (view.onDrop, view.onClick) = (onDrop, onClick) }

    final class Area: NSView {
        var onDrop: () -> Void = {}, onClick: () -> Void = {}
        private var grip: NSPoint?, isDragged = false
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { (grip, isDragged) = (event.locationInWindow, false) }
        override func mouseDragged(with event: NSEvent) {
            guard let window, let grip else { return }
            let mouse = window.convertPoint(toScreen: event.locationInWindow)
            // A hand is never quite still while it clicks.
            isDragged = isDragged || hypot(event.locationInWindow.x - grip.x, event.locationInWindow.y - grip.y) > 3
            guard isDragged else { return }
            window.setFrameOrigin(NSPoint(x: mouse.x - grip.x, y: mouse.y - grip.y))
        }
        override func mouseUp(with event: NSEvent) { grip = nil; isDragged ? onDrop() : onClick() }
    }
}

/// Where the person writes. AppKit's field, so that it has the keyboard at once when the bar opens, and one key more or
/// less decides what a text is for.
struct RequestField: NSViewRepresentable {
    @Bindable var model: BarModel
    let placeholder: String

    func makeNSView(context: Context) -> NSTextField {
        let field = Field(wrappingLabelWithString: "")
        (field.isEditable, field.isSelectable, field.drawsBackground, field.isBordered) = (true, true, false, false)
        (field.focusRingType, field.maximumNumberOfLines) = (.none, 6)
        (field.font, field.textColor) = (.systemFont(ofSize: 14), .theme(.popoverForeground))
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Your request")
        model.field = field
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != model.text { field.stringValue = model.text }
        field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.theme(.mutedForeground)])
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSTextField, context: Context) -> CGSize? {
        let width = proposal.width.map { $0.isFinite ? $0 : 300 } ?? 300
        guard width > 0 else { return nil }
        return CGSize(width: width, height: min(120, field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000)).height ?? 20))
    }

    /// The bar draws a new field when the state changes. Whoever is writing goes on in it.
    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            guard let window, window.isKeyWindow, window.makeFirstResponder(self) else { return }
            currentEditor()?.selectedRange = NSRange(location: stringValue.utf16.count, length: 0)
        }
        /// The caret and what is selected, in our colours and not the system's.
        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            if let editor = currentEditor() as? NSTextView {
                editor.insertionPointColor = .theme(.ring)
                editor.selectedTextAttributes = [.backgroundColor: NSColor.theme(.accent), .foregroundColor: NSColor.theme(.accentForeground)]
            }
            return true
        }
    }

    func makeCoordinator() -> Keys { Keys(model) }

    @MainActor final class Keys: NSObject, NSTextFieldDelegate {
        private let model: BarModel
        init(_ model: BarModel) { self.model = model }
        func controlTextDidChange(_ note: Notification) { if let field = note.object as? NSTextField { model.text = field.stringValue } }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
            switch command {
            case #selector(NSResponder.insertNewline): model.send()
            case #selector(NSResponder.cancelOperation): model.escape()
            default: return false
            }
            return true
        }
    }
}
