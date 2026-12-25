import AppKit

/// Things to press, click, hover, drag and scroll. Flipped so that frames read like the screen.
final class Board: NSView { override var isFlipped: Bool { true } }

/// Takes real input only, like a drawing canvas or a game.
final class Pad: NSView {
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { record("hover") }
    override func mouseDown(with event: NSEvent) { note("down", event) }
    override func mouseUp(with event: NSEvent) { note("up", event) }
    override func mouseDragged(with event: NSEvent) { note("dragged", event) }
    override func rightMouseDown(with event: NSEvent) { note("down", event) }
    override func rightMouseUp(with event: NSEvent) { note("up", event) }
    override func otherMouseDown(with event: NSEvent) { note("down", event) }
    override func otherMouseUp(with event: NSEvent) { note("up", event) }
    override func keyDown(with event: NSEvent) { record("padKey", quoted(event.characters ?? "")) }
    override func draw(_ dirtyRect: NSRect) { NSColor.systemTeal.setFill(); bounds.fill() }
    private func note(_ what: String, _ e: NSEvent) {
        let p = convert(e.locationInWindow, from: nil)
        record("pad", what, e.buttonNumber, e.clickCount, Int(p.x), Int(p.y))
    }
}

/// Something to pick up with a real drag session, as in Finder.
final class Parcel: NSView, NSDraggingSource {
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: "parcel" as NSString)
        let image = NSImage(size: bounds.size)
        image.lockFocus()
        NSColor.orange.setFill()
        bounds.fill()
        image.unlockFocus()
        item.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [item], event: event, source: self)
        record("lifted")
    }
    override func draw(_ dirtyRect: NSRect) { NSColor.orange.setFill(); bounds.fill() }
}

final class Shelf: NSView {
    var name = ""
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { record("dropped", name); return true }
    override func draw(_ dirtyRect: NSRect) { NSColor.lightGray.setFill(); bounds.fill() }
}

@MainActor func controlsScene(_ arguments: [String]) {
    recordEvents()
    let content = Board()
    func place(_ view: NSView, _ label: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double, role: NSAccessibility.Role? = nil) {
        view.frame = NSRect(x: x, y: y, width: w, height: h)
        view.setAccessibilityLabel(label)
        if let role { view.setAccessibilityElement(true); view.setAccessibilityRole(role) }
        content.addSubview(view)
    }
    let target = button("Target") { record("pressed", "Target") }
    place(target, "Target", 20, 10, 140, 30)
    place(button("Bystander") { record("pressed", "Bystander") }, "Bystander", 180, 10, 140, 30)

    let menu = NSPopUpButton()
    menu.addItems(withTitles: ["Red", "Green", "Blue"])
    let picked = Handler { record("picked", menu.titleOfSelectedItem ?? "") }
    retained.append(picked)
    menu.target = picked
    menu.action = #selector(Handler.fire)
    place(menu, "Colour", 340, 10, 140, 30)
    place(button("Ask") {
        record("pressed", "Ask")
        let alert = NSAlert()
        alert.messageText = "Really?"
        record("answered", alert.runModal().rawValue)
    }, "Ask", 500, 10, 80, 30)

    let combo = NSComboBox()
    combo.stringValue = "C7"
    combo.addItems(withObjectValues: ["A1", "C7"])
    place(combo, "Cell", 440, 330, 140, 26)

    let pad = Pad(), parcel = Parcel(), shelf = Shelf(), trap = Shelf()
    shelf.name = "Shelf"
    trap.name = "Trap"
    for s in [shelf, trap] { s.registerForDraggedTypes([.string]) }
    place(pad, "Pad", 20, 60, 200, 120, role: .image)
    place(parcel, "Parcel", 240, 60, 60, 60, role: .image)
    place(trap, "Trap", 330, 60, 80, 120, role: .image)
    place(shelf, "Shelf", 440, 60, 80, 120, role: .image)

    let slider = NSSlider(value: 0, minValue: 0, maxValue: 100, target: nil, action: nil)
    place(slider, "Volume", 20, 200, 200, 24)

    // A list that reuses its rows: scrolling changes what they show and leaves the buttons where they are.
    var first = 1
    let names = (0..<3).map { _ in NSTextField(labelWithString: "") }
    func fill() { for (i, name) in names.enumerated() { name.stringValue = "Item \(first + i)" } }
    for (i, name) in names.enumerated() {
        name.frame = NSRect(x: 20, y: 240 + Double(i) * 36, width: 80, height: 20)
        content.addSubview(name)
        place(button("Edit") { record("pressed", quoted("Item \(first + i)")) }, "Edit", 110, 235 + Double(i) * 36, 90, 30)
    }
    fill()

    let page = Board(frame: NSRect(x: 0, y: 0, width: 2000, height: 5000)), scroller = NSScrollView()
    let caption = NSTextField(labelWithString: "Top of the page")
    caption.frame = NSRect(x: 10, y: 10, width: 200, height: 20)
    page.addSubview(caption)
    scroller.documentView = page
    scroller.hasVerticalScroller = true
    scroller.hasHorizontalScroller = true
    place(scroller, "Page", 240, 200, 300, 160)
    scroller.contentView.postsBoundsChangedNotifications = true
    NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroller.contentView, queue: .main) { _ in
        MainActor.assumeIsolated { record("scrolled", Int(scroller.contentView.bounds.minX), Int(scroller.contentView.bounds.minY)) }
    }

    let main = window("Controls", [], size: NSSize(width: 600, height: 380))
    main.contentView = content
    main.acceptsMouseMovedEvents = true
    let home = main.frame.origin
    var decoy: NSButton?
    obey(arguments.first) { words in
        switch words[0] {
        case "swap": // another button takes its place
            let other = button("Decoy") { record("pressed", "Decoy") }
            other.setAccessibilityLabel("Decoy")
            other.frame = target.frame
            target.removeFromSuperview()
            content.addSubview(other)
            decoy = other
        case "relabel": // the same button, but it now does something else
            target.title = "Decoy"
            target.setAccessibilityLabel("Decoy")
        case "recycle": first += 1; fill()
        case "surprise": place(button("Surprise") { record("pressed", "Surprise") }, "Surprise", 530, 70, 60, 30)
        case "disable": target.isEnabled = false
        case "move": main.setFrameOrigin(NSPoint(x: home.x + Double(words[1])!, y: home.y + Double(words[2])!))
        case "reset":
            decoy?.removeFromSuperview()
            decoy = nil
            target.title = "Target"
            target.setAccessibilityLabel("Target")
            target.isEnabled = true
            if target.superview == nil { content.addSubview(target) }
            first = 1
            fill()
            scroller.contentView.scroll(to: .zero)
            slider.doubleValue = 0
            main.setFrameOrigin(home)
            NSApp.activate(ignoringOtherApps: true)
            main.makeKeyAndOrderFront(nil)
        case "pad": main.makeFirstResponder(pad)
        case "volume": record("volume", Int(slider.doubleValue.rounded()))
        default: break
        }
    }
}
