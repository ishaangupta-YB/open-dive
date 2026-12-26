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

    /// Moves at once, since something may wait for the place to be free, but grows and shrinks softly.
    func go(to frame: NSRect) {
        guard frame != goal || frame != self.frame && !isOnItsWay else { return }
        let grows = isVisible && goal.map { $0.size != frame.size && $0.maxY == frame.maxY && $0.midX == frame.midX } ?? false && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        goal = frame
        guard grows else {
            // Whatever is still running would carry it back.
            if isOnItsWay { NSAnimationContext.runAnimationGroup { $0.duration = 0; animator().setFrame(frame, display: true) } }
            arrivesAt = 0
            return frame.size == self.frame.size ? setFrameOrigin(frame.origin) : setFrame(frame, display: true)
        }
        arrivesAt = ProcessInfo.processInfo.systemUptime + Self.growth
        NSAnimationContext.runAnimationGroup {
            ($0.duration, $0.timingFunction) = (Self.growth, CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1))
            animator().setFrame(frame, display: true)
        }
    }
    private static let growth = 0.22
    private var isOnItsWay: Bool { ProcessInfo.processInfo.systemUptime < arrivesAt }

    /// Shows it, coming up out of nothing in the time a glance takes.
    func appear() {
        alphaValue = 0.3
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.14; animator().alphaValue = 1 }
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

/// The blurred, rounded sheet both windows are drawn on. AppKit's, because it also follows Reduce Transparency and
/// Increase Contrast, and stays bright while another app is in front.
struct Sheet: NSViewRepresentable {
    static let corner = 20.0
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        (view.material, view.blendingMode, view.state) = (.popover, .behindWindow, .active)
        let r = Self.corner, mask = NSImage(size: NSSize(width: 2 * r + 1, height: 2 * r + 1), flipped: false) { NSBezierPath(roundedRect: $0, xRadius: r, yRadius: r).fill(); return true }
        mask.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        mask.resizingMode = .stretch
        view.maskImage = mask
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private struct OnSheet: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var isSolid
    func body(content: Content) -> some View {
        let isDark = scheme == .dark, shape = RoundedRectangle(cornerRadius: Sheet.corner, style: .circular)
        content
            .clipShape(shape)
            // The blur alone lets a white page shine through until light text is hard to read.
            .background { shape.fill((isDark ? Color(red: 0.105, green: 0.11, blue: 0.125) : .white).opacity(isSolid ? 1 : isDark ? 0.8 : 0.76)) }
            .background { Sheet() }
            // Light falls on the upper edge, and a fine line holds the sheet together on ground of its own colour.
            .overlay { shape.inset(by: 0.5).stroke(LinearGradient(colors: [.white.opacity(isDark ? 0.22 : 0.9), .white.opacity(isDark ? 0.05 : 0.25)], startPoint: .top, endPoint: .bottom), lineWidth: 1).allowsHitTesting(false) }
            .overlay { shape.strokeBorder(.black.opacity(isDark ? 0.35 : 0.13), lineWidth: 0.5).allowsHitTesting(false) }
    }
}

extension View {
    func onSheet() -> some View { modifier(OnSheet()) }
}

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
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) { view.onDrop = onDrop }

    final class Area: NSView {
        var onDrop: () -> Void = {}
        private var grip: NSPoint?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { grip = event.locationInWindow }
        override func mouseDragged(with event: NSEvent) {
            guard let window, let grip else { return }
            let mouse = window.convertPoint(toScreen: event.locationInWindow)
            window.setFrameOrigin(NSPoint(x: mouse.x - grip.x, y: mouse.y - grip.y))
        }
        override func mouseUp(with event: NSEvent) { grip = nil; onDrop() }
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
        field.font = .systemFont(ofSize: 15.5)
        field.delegate = context.coordinator
        field.setAccessibilityLabel("Your request")
        model.field = field
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        if field.stringValue != model.text { field.stringValue = model.text }
        field.placeholderString = placeholder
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
