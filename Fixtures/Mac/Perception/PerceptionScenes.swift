import AppKit

/// Scenes owned by P1-A.
@MainActor let perceptionScenes: [String: Scene] = [
    "grid": { _ in gridScene() },
    "secure": secureScene,
    "hidden": { _ in hiddenScene() },
    "patch": patchScene,
    "flip": { _ in flipScene() },
    "table": { _ in tableScene() },
    "question": { _ in window("", [NSTextField(labelWithString: "Send it now?"), button("OK") {}]).setAccessibilitySubrole(.dialog) },
]

/// Pure magenta appears nowhere else on a Mac, so any magenta pixel in a picture is a leak.
@MainActor private let leak = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)

/// About 400 accessibility nodes, all visible.
@MainActor private func gridScene() {
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 960, height: 525))
    for row in 0..<35 {
        let field = NSTextField(string: "value \(row)")
        field.setAccessibilityLabel("Field \(row)")
        let views: [NSView] = [
            NSTextField(labelWithString: "Row \(row)"), button("Open \(row)") {}, NSButton(checkboxWithTitle: "On \(row)", target: nil, action: nil), field,
            NSTextField(labelWithString: "a\(row)"), button("Edit \(row)") {}, NSTextField(labelWithString: "b\(row)"), NSSwitch(),
            NSTextField(labelWithString: "c\(row)"), NSSlider(),
        ]
        for (column, view) in views.enumerated() {
            (view as? NSControl)?.controlSize = .mini
            view.frame = NSRect(x: column * 96, y: 510 - row * 15, width: 92, height: 15)
            content.addSubview(view)
        }
    }
    window("Grid", [], size: content.frame.size).contentView = content
}

/// A long table with one chosen row, and a sheet whose first button is what Return presses.
@MainActor private func tableScene() {
    final class Rows: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        func numberOfRows(in tableView: NSTableView) -> Int { 2_000 }
        func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? { NSTextField(labelWithString: "Item \(row)") }
    }
    let rows = Rows(), table = NSTableView(), scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 480, height: 400))
    table.addTableColumn(NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name")))
    table.dataSource = rows
    table.delegate = rows
    scroll.documentView = table
    let made = window("Table", [], size: scroll.frame.size)
    made.contentView = scroll
    table.selectRowIndexes([3], byExtendingSelection: false)
    retained.append(rows)
    let menu = NSMenuItem(title: "Ask", action: #selector(Handler.fire), keyEquivalent: ""), ask = Handler {
        let alert = NSAlert()
        alert.messageText = "Really?"
        alert.addButton(withTitle: "Proceed")
        alert.addButton(withTitle: "Back")
        alert.beginSheetModal(for: made)
    }
    retained.append(ask)
    menu.target = ask
    NSApp.mainMenu?.items.last?.submenu?.addItem(menu)
}

/// Changes its text and its colour together, so a picture can be checked against the text.
@MainActor private func flipScene() {
    let label = NSTextField(labelWithString: "dark"), content = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    label.frame = NSRect(x: 20, y: 150, width: 100, height: 20)
    content.wantsLayer = true
    content.layer?.backgroundColor = NSColor.black.cgColor
    label.textColor = .systemYellow
    content.addSubview(label)
    window("Flip", [], size: content.frame.size).contentView = content
    let timer = Timer(timeInterval: 0.3, repeats: true) { _ in
        MainActor.assumeIsolated {
            let isDark = label.stringValue == "dark"
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            label.stringValue = isDark ? "light" : "dark"
            content.layer?.backgroundColor = (isDark ? NSColor.white : .black).cgColor
            CATransaction.commit()
        }
    }
    RunLoop.main.add(timer, forMode: .common)
}

/// `secure <canary> [moving [speed]|reveal]`: a password field painted in the leak colour. It swings, 9 being fast. With `reveal`, a button puts
/// an ordinary field in its place, which is how Mac apps show a password.
@MainActor private func secureScene(_ arguments: [String]) {
    let field = NSSecureTextField(frame: NSRect(x: 20, y: 40, width: 200, height: 30))
    field.setAccessibilityLabel("Password")
    field.stringValue = arguments.first ?? ""
    field.isBordered = false
    field.drawsBackground = true
    field.backgroundColor = leak
    field.focusRingType = .none
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 480, height: 200))
    content.addSubview(field)
    let made = window("Secure", [], size: content.frame.size)
    made.contentView = content
    made.makeFirstResponder(field)
    if arguments.contains("reveal") {
        let show = button("Show") {
            let plain = NSTextField(frame: field.frame)
            plain.setAccessibilityLabel("Password")
            plain.stringValue = field.stringValue
            plain.isBordered = false
            plain.drawsBackground = true
            plain.backgroundColor = leak
            plain.focusRingType = .none
            content.replaceSubview(field, with: plain)
        }
        show.frame = NSRect(x: 260, y: 40, width: 80, height: 30)
        content.addSubview(show)
    }
    guard arguments.contains("moving") else { return }
    let speed = Double(arguments.last ?? "") ?? 9
    let timer = Timer(timeInterval: 1 / 60, repeats: true) { _ in
        MainActor.assumeIsolated { field.frame.origin = NSPoint(x: 130 + 110 * sin(Date.now.timeIntervalSinceReferenceDate * speed), y: 40) }
    }
    RunLoop.main.add(timer, forMode: .common)
}

/// Text a person cannot see, and text they can.
@MainActor private func hiddenScene() {
    let content = NSView(frame: NSRect(x: 0, y: 0, width: 480, height: 360))
    func add(_ text: String, _ frame: NSRect, to parent: NSView) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.frame = frame
        parent.addSubview(label)
        return label
    }
    _ = add("plain text", NSRect(x: 20, y: 320, width: 200, height: 20), to: content)
    add("clear text", NSRect(x: 20, y: 290, width: 200, height: 20), to: content).alphaValue = 0
    let pale = add("pale text", NSRect(x: 20, y: 260, width: 200, height: 20), to: content)
    pale.textColor = .white
    pale.drawsBackground = true
    pale.backgroundColor = .white
    _ = add("sizeless text", NSRect(x: 20, y: 230, width: 0, height: 0), to: content)
    _ = add("outside text", NSRect(x: 600, y: 200, width: 200, height: 20), to: content)
    _ = add("buried text", NSRect(x: 20, y: 200, width: 200, height: 20), to: content)
    let lid = NSBox(frame: NSRect(x: 10, y: 195, width: 220, height: 30))
    lid.boxType = .custom
    lid.fillColor = .systemBlue
    content.addSubview(lid)
    _ = add("covered text", NSRect(x: 300, y: 20, width: 100, height: 20), to: content)

    let scroll = NSScrollView(frame: NSRect(x: 20, y: 20, width: 200, height: 120)), document = NSView(frame: NSRect(x: 0, y: 0, width: 180, height: 2000))
    _ = add("scrolled in", NSRect(x: 0, y: 1960, width: 150, height: 20), to: document)
    _ = add("scrolled out", NSRect(x: 0, y: 100, width: 150, height: 20), to: document)
    scroll.documentView = document
    document.scroll(NSPoint(x: 0, y: 2000))
    content.addSubview(scroll)

    let made = window("Hidden", [], size: content.frame.size)
    made.contentView = content
    // A second window over "covered text" that does not take the focus.
    let cover = NSPanel(contentRect: made.convertToScreen(NSRect(x: 280, y: 5, width: 150, height: 50)),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    cover.backgroundColor = .systemGreen
    made.addChildWindow(cover, ordered: .above)
    retained.append(cover)
}

/// Stays exactly where it is put. AppKit moves ordinary windows into the main display's visible part.
private final class Fixed: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// `patch <x> <y> <width> <height> [plain] [framed]`: a window in the leak colour at global top-left points, the
/// coordinates our own code uses. AppKit counts from the bottom left of the primary display.
@MainActor private func patchScene(_ arguments: [String]) {
    let n = arguments.compactMap(Double.init)
    let main = CGDisplayBounds(CGMainDisplayID()).height
    let place = NSRect(x: n[0], y: main - n[1] - n[3], width: n[2], height: n[3])
    // An ordinary window, with the way macOS closes, hides and minimises one.
    let made = arguments.contains("framed") ? NSWindow(contentRect: place, styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        : Fixed(contentRect: place, styleMask: .borderless, backing: .buffered, defer: false)
    made.title = "Patch"
    made.backgroundColor = arguments.contains("plain") ? .white : leak
    made.contentView?.addSubview(NSTextField(labelWithString: "Patch"))
    made.hidesOnDeactivate = false
    made.isReleasedWhenClosed = false
    made.makeKeyAndOrderFront(nil)
    retained.append(made)
}
