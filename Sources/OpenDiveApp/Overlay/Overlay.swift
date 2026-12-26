import AppKit
import OpenDiveCore
import OpenDiveMac

/// One panel for each display, all showing the same picture, each its own part of it. Nothing runs while nothing
/// changes: movement is left to Core Animation, and the pointer is only watched while there is something to clear.
@MainActor final class Overlay {
    private(set) var panels: [UInt32: OverlayPanel] = [:]
    private(set) var layout = OverlayLayout()
    private var screens: ScreenLayout?, content = OverlayContent()
    private let sharing: NSWindow.SharingType, reducesMotion: @MainActor () -> Bool
    /// While macOS asks something nothing is drawn: a bubble beside a permission box could say "click Allow", with our name on it.
    private let isMacAsking: @MainActor () -> Bool
    private(set) var isSilent = false
    private var ear: Task<Void, Never>?, drag: Any?
    /// How fast the pointer travels. The driver waits as long.
    var pace = Preferences.Pace.balanced
    let onClear: @MainActor (Mark.ID) -> Void
    private let clearing: Clearing
    nonisolated(unsafe) private var observer: (any NSObjectProtocol)?

    /// `sharing` is only different in tests that take pictures of the overlay.
    init(sharing: NSWindow.SharingType = .none, reducesMotion: @escaping @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
         isMacAsking: @escaping @MainActor () -> Bool = { SystemQuestion.isShown }, onClear: @escaping @MainActor (Mark.ID) -> Void) {
        self.sharing = sharing
        self.reducesMotion = reducesMotion
        self.isMacAsking = isMacAsking
        self.onClear = onClear
        clearing = Clearing(sharing: sharing, onClear: onClear)
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.displaysChanged() }
        }
        displaysChanged()
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func show(_ new: OverlayContent) {
        guard new != content else { return }
        // The agent goes on, and its next click may be meant for what is under the X.
        if !new.isWaiting, content.isWaiting || new.cursor != content.cursor { clearing.hide() }
        content = new
        listen()
        watchDrag()
        draw()
    }

    /// Only while the agent drags, and only its own events: they carry its mark.
    private func watchDrag() {
        guard content.cursor?.gesture == .drag else { (drag, _) = (nil, drag.map(NSEvent.removeMonitor)); return }
        guard drag == nil else { return }
        drag = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] event in
            guard let self, let screens, event.cgEvent.map(PersonInput.isOurs) ?? false else { return }
            let mouse = screens.screen(Point(x: NSEvent.mouseLocation.x, y: NSEvent.mouseLocation.y))
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for panel in panels.values { panel.scene.cursor.carry(to: mouse) }
            CATransaction.commit()
        }
    }

    /// Only while there is something a model wrote or drew.
    private func listen() {
        let hasWords = !content.marks.isEmpty || content.reply != nil
        isSilent = hasWords && isMacAsking()
        guard hasWords else { (ear, _) = (nil, ear?.cancel()); return }
        guard ear == nil else { return }
        ear = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled else { return }
                let now = isMacAsking()
                if now != isSilent { isSilent = now; draw() }
            }
        }
    }

    private func displaysChanged() {
        let old = panels
        screens = ScreenLayout(NSScreen.screens.compactMap { s in s.displayID.map { ($0, Rect(window: s.frame), Rect(window: s.visibleFrame)) } })
        panels = [:]
        for display in screens?.displays ?? [] {
            let panel = old[display.id] ?? OverlayPanel(sharing: sharing)
            panel.onAppearance = { [weak self] in self?.draw() }
            panel.cover(display, in: screens!)
            panels[display.id] = panel
        }
        for (id, panel) in old where panels[id] == nil { panel.close() }
        draw()
    }

    private func draw() {
        guard let screens else { return }
        var content = content
        if isSilent { (content.marks, content.reply) = ([], nil) }
        let ours = NSApp?.windows.filter { $0.isVisible && !($0 is OverlayPanel) && !($0 is ClearPanel) }.map { screens.screen(Rect(window: $0.frame)) } ?? []
        layout = OverlayLayout(marks: content.marks, reply: content.reply, cursor: content.cursor?.at, on: screens, keepClear: ours, after: layout, measure: Words.size)
        let isStill = reducesMotion()
        let mouse = NSEvent.mouseLocation, home = CGPoint(screens.screen(Point(x: mouse.x, y: mouse.y)))
        for panel in panels.values { panel.scene.show(layout, content.cursor, from: home, pace: pace, isWaiting: content.isWaiting, isStill: isStill, mode: NSApp?.effectiveAppearance.mode ?? .light) }
        if content.isEmpty {
            // Once everything has faded.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, self.content.isEmpty || isSilent else { return }
                for panel in panels.values { panel.orderOut(nil) }
            }
        } else {
            for panel in panels.values where !panel.isVisible { panel.orderFrontRegardless() }
        }
        clearing.update(layout, screens)
    }
}

/// Lies over everything and is there for nobody but the eye.
final class OverlayPanel: NSPanel {
    /// Above open menus, so that a mark can point at an item. Our bar and its questions are above this.
    static let aboveMenus = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)

    let scene = OverlayScene()
    var onAppearance: () -> Void = {}

    init(sharing: NSWindow.SharingType) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setUp(sharing)
        ignoresMouseEvents = true
        setAccessibilityElement(false)
        setAccessibilityHidden(true)
        let view = Flipped()
        view.onAppearance = { [weak self] in self?.onAppearance() }
        view.layer = scene.root // before wantsLayer, so that the layers are ours
        view.wantsLayer = true
        contentView = view
    }

    func cover(_ display: ScreenLayout.Display, in screens: ScreenLayout) {
        setFrame(NSRect(screens.window(display.frame)), display: true)
        scene.place(display.frame, scale: backingScaleFactor)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    /// AppKit turns the layer's y axis the way the view's goes, whatever the layer says itself.
    private final class Flipped: NSView {
        var onAppearance: () -> Void = {}
        override var isFlipped: Bool { true }
        override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); onAppearance() }
    }
    /// AppKit would keep it below the menu bar.
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
}

extension NSPanel {
    /// What every window of the overlay has in common.
    fileprivate func setUp(_ sharing: NSWindow.SharingType) {
        level = OverlayPanel.aboveMenus
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        sharingType = sharing
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
    }
}

/// The X that clears one mark. The overlay lets every click through, so this small panel takes the click instead. It is
/// there only while the pointer rests at a mark, beside the pointer and never under it.
@MainActor final class Clearing {
    /// How long the pointer has to rest, and how long after that a click still goes to whatever is below: someone
    /// about to click there has not seen the X yet.
    static let rest = Duration.milliseconds(250), lead = Duration.milliseconds(300)

    let panel: ClearPanel
    private(set) var shown: Mark.ID?
    private let onClear: @MainActor (Mark.ID) -> Void
    private var layout = OverlayLayout(), screens: ScreenLayout?
    private var monitors: [Any] = [], waiting: Task<Void, Never>?, at = Point<ScreenSpace>(x: 0, y: 0)

    init(sharing: NSWindow.SharingType, onClear: @escaping @MainActor (Mark.ID) -> Void) {
        self.onClear = onClear
        panel = ClearPanel(sharing: sharing)
        panel.onPress = { [weak self] in
            guard let self, let id = shown else { return }
            hide()
            self.onClear(id)
        }
    }

    func update(_ new: OverlayLayout, _ screens: ScreenLayout) {
        self.screens = screens
        if let shown {
            let old = layout.items.first { $0.id == shown }, now = new.items.first { $0.id == shown }
            if now == nil || now?.box != old?.box || now?.outline != old?.outline { hide() }
        }
        layout = new
        if layout.items.isEmpty { stop() } else if monitors.isEmpty { start() }
    }

    private func start() {
        // The first sees the pointer over other apps, the second over our own windows. Neither can change anything.
        monitors = [NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] e in self?.moved(e) },
                    NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] e in self?.moved(e); return e }].compactMap { $0 }
    }

    private func stop() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        hide()
    }

    private func moved(_ event: NSEvent) {
        // The agent's own movements say nothing about what the person wants. Programs mark theirs, a mouse does not.
        guard let screens, event.cgEvent?.getIntegerValueField(.eventSourceUserData) ?? 0 == 0 else { return }
        at = screens.screen(Point(x: NSEvent.mouseLocation.x, y: NSEvent.mouseLocation.y))
        let item = layout.item(at: at)
        if let shown {
            if item?.id == shown || screens.screen(Rect(window: panel.frame)).contains(at, margin: 8) { return }
            hide()
        }
        waiting?.cancel()
        guard let item else { return }
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: Self.rest)) != nil else { return }
            self?.offer(item.id)
        }
    }

    private func offer(_ id: Mark.ID) {
        guard let screens, let item = layout.items.first(where: { $0.id == id }), layout.item(at: at)?.id == id, let place = layout.button(for: item, pointer: at, on: screens) else { return }
        shown = id
        panel.ignoresMouseEvents = true
        panel.setFrame(NSRect(screens.window(place)), display: true)
        panel.orderFrontRegardless()
        waiting = Task { [weak self] in
            guard (try? await Task.sleep(for: Self.lead)) != nil else { return }
            self?.panel.ignoresMouseEvents = false
        }
    }

    func hide() {
        waiting?.cancel()
        shown = nil
        panel.ignoresMouseEvents = true
        panel.orderOut(nil)
    }
}

final class ClearPanel: NSPanel {
    var onPress: @MainActor () -> Void = {}

    init(sharing: NSWindow.SharingType) {
        let size = OverlayLayout.buttonSize
        super.init(contentRect: NSRect(x: 0, y: 0, width: size, height: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        setUp(sharing)
        acceptsMouseMovedEvents = true
        contentView = Cross { [weak self] in self?.onPress() }
    }

    /// Posted when the X begins or ends to take clicks, which AppKit tells nobody.
    static let didChange = Notification.Name("ClearPanel.didChange")
    override var ignoresMouseEvents: Bool { didSet { if ignoresMouseEvents != oldValue { NotificationCenter.default.post(name: Self.didChange, object: self) } } }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }

    private final class Cross: NSView {
        private let press: @MainActor () -> Void
        init(_ press: @escaping @MainActor () -> Void) {
            self.press = press
            super.init(frame: .zero)
            setAccessibilityElement(true)
            setAccessibilityRole(.button)
            setAccessibilityLabel("Clear this mark")
        }
        required init?(coder: NSCoder) { nil }

        override func draw(_ dirtyRect: NSRect) {
            let disc = NSBezierPath(ovalIn: bounds.insetBy(dx: 1.5, dy: 1.5)), cross = NSBezierPath()
            NSColor.theme(.popoverForeground).setFill()
            NSColor.theme(.popover).setStroke()
            disc.lineWidth = 1.5
            disc.fill()
            disc.stroke()
            let arm = bounds.insetBy(dx: 7.5, dy: 7.5)
            for (a, b) in [(NSPoint(x: arm.minX, y: arm.minY), NSPoint(x: arm.maxX, y: arm.maxY)), (NSPoint(x: arm.minX, y: arm.maxY), NSPoint(x: arm.maxX, y: arm.minY))] { cross.move(to: a); cross.line(to: b) }
            cross.lineWidth = 2
            cross.lineCapStyle = .round
            cross.stroke()
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) { if bounds.contains(convert(event.locationInWindow, from: nil)) { press() } }
        /// macOS may ask from another thread. Role and label are set above for that reason: an override would trap there.
        nonisolated override func accessibilityPerformPress() -> Bool { Task { @MainActor in press() }; return true }
    }
}

extension NSScreen {
    var displayID: UInt32? { (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value }
}

extension Rect where Space == WindowSpace {
    init(window r: NSRect) { self.init(x: r.minX, y: r.minY, width: r.width, height: r.height) }
}

extension Rect where Space == ScreenSpace {
    fileprivate func contains(_ p: Point<ScreenSpace>, margin: Double) -> Bool { Rect(x: minX - margin, y: minY - margin, width: size.width + 2 * margin, height: size.height + 2 * margin).contains(p) }
}

extension NSRect {
    init(_ r: Rect<WindowSpace>) { self.init(x: r.minX, y: r.minY, width: r.size.width, height: r.size.height) }
}
