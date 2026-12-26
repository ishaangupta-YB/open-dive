import AppKit
import OpenDiveCore

/// The icon in the menu bar: what is going on, and the way to everything when the bar is hidden.
@MainActor final class MenuBar: NSObject, NSMenuDelegate {
    private let app: AppContext
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(_ app: AppContext) {
        self.app = app
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        follow { [weak self] in if let self { draw(app.session.state) } }
    }

    private func draw(_ state: SessionState) {
        let face = Face(state), words = "\(Brand.name): \(face.name)" + (state.isRecording ? ", recording for debugging" : "")
        let symbol = state.isRecording ? "record.circle" : face.outline == .triangle ? "exclamationmark.triangle" : face.outline == .ring ? "cursorarrow.motionlines" : face.symbol
        // At rest it is the logo, else whatever is going on.
        item.button?.image = symbol.hasPrefix("cursorarrow") && face.outline == .none ? Self.logo(words) : NSImage(systemSymbolName: symbol, accessibilityDescription: words)
        item.button?.toolTip = words
    }

    private static func logo(_ words: String) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // The logo in one colour: the water is the gap between its two halves.
            for isBelow in [false, true] {
                context.saveGState()
                context.addPath(LogoShape.water(18, isBelow: isBelow, by: isBelow ? 0.035 : -0.035))
                context.clip()
                context.addPath(LogoShape.pointer(18))
                context.fillPath()
                context.restoreGState()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = words
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ key: String, _ act: Selector) { menu.addItem(withTitle: title, action: act, keyEquivalent: key).target = self }
        let state = app.session.state, face = Face(state)
        menu.addItem(withTitle: ScreenText.clean([face.name, face.title].filter { !$0.isEmpty }.joined(separator: ": "), limit: 60), action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        add("Show Command Bar (\(ShortcutCheck.text(app.preferences.value.shortcut)))", "", #selector(showBar))
        if state.hasTask { add("Stop", ".", #selector(stop)) }
        add("Settings…", ",", #selector(showSettings))
        add("Setup…", "", #selector(showSetup))
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(Brand.name)", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    @objc private func showBar() { app.show(.bar) }
    @objc private func stop() { app.session.send(.stop) }
    @objc private func showSettings() { app.show(.settings()) }
    @objc private func showSetup() { app.show(.setup) }
}

/// Never seen, because the app has no Dock icon, but without it no field of ours knows ⌘V.
@MainActor enum MainMenu {
    static func install() {
        guard let app = NSApp, app.mainMenu == nil else { return }
        let main = NSMenu(), own = NSMenu(title: Brand.name), edit = NSMenu(title: "Edit"), window = NSMenu(title: "Window")
        own.addItem(withTitle: "Quit \(Brand.name)", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        for menu in [own, edit, window] {
            let item = NSMenuItem()
            item.submenu = menu
            main.addItem(item)
        }
        app.mainMenu = main
    }
}
