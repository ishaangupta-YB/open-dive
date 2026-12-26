import AppKit
import OpenDiveCore

/// The icon in the menu bar: what is going on, and the way to everything when the bar is hidden.
@MainActor final class MenuBar: NSObject, NSMenuDelegate {
    private let app: AppContext
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(_ app: AppContext) {
        self.app = app
        super.init()
        // Without a word macOS puts a new icon to the far left, and that is the first one to vanish behind the notch.
        let place = "NSStatusItem Preferred Position \(Self.name)"
        if UserDefaults.standard.object(forKey: place) == nil { UserDefaults.standard.set(0, forKey: place) }
        item.autosaveName = Self.name
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        follow { [weak self] in if let self { draw(app.session.state) } }
    }

    private static let name = "status"
    /// False when macOS had no room for it, or was told not to show it.
    static var isShown: Bool {
        guard let window = NSApp.windows.first(where: { $0.className.contains("StatusBar") }), let screen = window.screen else { return false }
        // Beside the notch, not under it.
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, window.frame.midX > left.maxX, window.frame.midX < right.minX { return false }
        return screen.frame.intersects(window.frame) && window.occlusionState.contains(.visible)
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
            // The icon of the app in one colour: a tile, and the pointer is the hole in it. A thin outline would be lost among the others.
            let tile = CGRect(x: 1, y: 1, width: 16, height: 16)
            context.addPath(CGPath(roundedRect: tile, cornerWidth: 4.5, cornerHeight: 4.5, transform: nil))
            var into = CGAffineTransform(translationX: 1, y: 1)
            if let pointer = LogoShape.pointer(16).copy(using: &into) { context.addPath(pointer) }
            context.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = words
        return image
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        fill(menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(Brand.name)", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    /// The same for the menu bar and the Dock, which has a Quit of its own.
    func fill(_ menu: NSMenu) {
        func add(_ title: String, _ key: String, _ act: Selector) { menu.addItem(withTitle: title, action: act, keyEquivalent: key).target = self }
        let state = app.session.state, face = Face(state)
        menu.addItem(withTitle: ScreenText.clean([face.name, face.title].filter { !$0.isEmpty }.joined(separator: ": "), limit: 60), action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        add("Show Command Bar (\(ShortcutCheck.text(app.preferences.value.shortcut)))", "", #selector(showBar))
        if state.hasTask { add("Stop", ".", #selector(stop)) }
        if !state.hasTask, app.preferences.value.voiceConsent != nil { add(state.input == .voice ? "Stop Listening" : "Speak (hold \(app.preferences.value.talkKeyName))", "", #selector(speak)) }
        menu.addItem(.separator())
        add("Open \(Brand.name)", "", #selector(showHome))
        add("Settings…", ",", #selector(showSettings))
    }

    @objc private func showBar() { app.show(.bar) }
    @objc private func stop() { app.session.send(.stop) }
    @objc private func showSettings() { app.show(.settings()) }
    @objc private func showHome() { app.show(.settings(.home)) }
    @objc private func speak() { (app.parts.lazy.compactMap { $0 as? BarPart }.first)?.model.switchInput() }
}

/// The menus of the app. Without them no field of ours would know ⌘V.
@MainActor enum MainMenu {
    /// Opens our own windows. Kept here, since a menu item does not keep its target.
    private static var target: Target?
    @MainActor private final class Target: NSObject {
        let app: AppContext
        init(_ app: AppContext) { self.app = app }
        @objc func about() { app.show(.settings(.about)) }
        @objc func settings() { app.show(.settings()) }
        @objc func home() { app.show(.settings(.home)) }
        @objc func bar() { app.show(.bar) }
    }

    static func install(_ context: AppContext) {
        // An app in the Dock already has a menu from macOS, with nothing in it but Quit.
        guard let app = NSApp, target == nil else { return }
        let target = Target(context), main = NSMenu()
        self.target = target
        func menu(_ title: String, _ items: [(title: String, action: Selector, key: String, ours: Bool)?]) -> NSMenu {
            let menu = NSMenu(title: title)
            for item in items {
                guard let item else { menu.addItem(.separator()); continue }
                let new = menu.addItem(withTitle: item.title, action: item.action, keyEquivalent: item.key)
                if item.ours { new.target = target }
            }
            let place = NSMenuItem()
            place.submenu = menu
            main.addItem(place)
            return menu
        }
        let own = menu(Brand.name, [
            ("About \(Brand.name)", #selector(Target.about), "", true), nil, ("Settings…", #selector(Target.settings), ",", true), nil,
            ("Hide \(Brand.name)", #selector(NSApplication.hide), "h", false), ("Hide Others", #selector(NSApplication.hideOtherApplications), "h", false), ("Show All", #selector(NSApplication.unhideAllApplications), "", false), nil,
            ("Quit \(Brand.name)", #selector(NSApplication.terminate), "q", false),
        ])
        own.item(withTitle: "Hide Others")?.keyEquivalentModifierMask = [.command, .option]
        _ = menu("Edit", [
            ("Undo", Selector(("undo:")), "z", false), ("Redo", Selector(("redo:")), "Z", false), nil, ("Cut", #selector(NSText.cut(_:)), "x", false),
            ("Copy", #selector(NSText.copy(_:)), "c", false), ("Paste", #selector(NSText.paste(_:)), "v", false), ("Select All", #selector(NSText.selectAll(_:)), "a", false),
        ])
        app.windowsMenu = menu("Window", [
            ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", false), ("Close", #selector(NSWindow.performClose(_:)), "w", false), nil,
            (Brand.name, #selector(Target.home), "0", true), ("Command Bar", #selector(Target.bar), "", true), nil, ("Bring All to Front", #selector(NSApplication.arrangeInFront), "", false),
        ])
        app.mainMenu = main
    }
}
