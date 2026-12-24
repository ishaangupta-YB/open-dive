import AppKit

/// Scenes owned by P1-A.
@MainActor let perceptionScenes: [String: Scene] = [
    "grid": { _ in gridScene() },
    "secure": secureScene,
    "hidden": { _ in hiddenScene() },
    "patch": patchScene,
]

/// Pure magenta appears nowhere else on a Mac, so any magenta pixel in a picture is a leak.
@MainActor private let leak = NSColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)

/// 400 visible controls and labels.
@MainActor private func gridScene() {
    let rows = (0..<40).map { row in
        let field = NSTextField(string: "value \(row)")
        field.setAccessibilityLabel("Field \(row)")
        let views: [NSView] = [
            NSTextField(labelWithString: "Row \(row)"), button("Open \(row)") {}, NSButton(checkboxWithTitle: "On \(row)", target: nil, action: nil), field,
            NSTextField(labelWithString: "a\(row)"), button("Edit \(row)") {}, NSTextField(labelWithString: "b\(row)"), NSSwitch(),
            NSTextField(labelWithString: "c\(row)"), NSSlider(),
        ]
        for case let control as NSControl in views { control.controlSize = .mini }
        let stack = NSStackView(views: views)
        stack.spacing = 4
        return stack
    }
    let made = window("Grid", rows, size: NSSize(width: 900, height: 660))
    (made.contentView as? NSStackView)?.spacing = 1
}

/// `secure <canary> [moving]`: a password field painted in the leak colour.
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
    guard arguments.contains("moving") else { return }
    let timer = Timer(timeInterval: 1 / 60, repeats: true) { _ in
        MainActor.assumeIsolated { field.frame.origin = NSPoint(x: 130 + 110 * sin(Date.now.timeIntervalSinceReferenceDate * 9), y: 40) }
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

/// `patch <x> <y> <width> <height>`: a borderless leak-coloured window at global top-left points, the
/// coordinates our own code uses. AppKit counts from the bottom left of the primary display.
@MainActor private func patchScene(_ arguments: [String]) {
    let n = arguments.compactMap(Double.init)
    let main = CGDisplayBounds(CGMainDisplayID()).height
    let made = NSPanel(contentRect: NSRect(x: n[0], y: main - n[1] - n[3], width: n[2], height: n[3]),
                       styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
    made.title = "Patch"
    made.titleVisibility = .hidden
    made.titlebarAppearsTransparent = true
    made.backgroundColor = leak
    made.hidesOnDeactivate = false
    made.makeKeyAndOrderFront(nil)
    retained.append(made)
}
