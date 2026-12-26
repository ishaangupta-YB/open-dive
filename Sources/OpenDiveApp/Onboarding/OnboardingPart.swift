import AppKit
import OpenDiveCore
import OpenDiveMac
import SwiftUI

/// The first run, and whichever of its steps is missing later.
final class OnboardingPart: AppPart {
    private let app: AppContext
    private(set) lazy var model = SetupModel(app)
    private(set) var window: NSWindow?
    private var listener: Task<Void, Never>?
    private var closing: (any NSObjectProtocol)?

    init(_ app: AppContext) { self.app = app }

    func launch() {
        // Without a driver nothing can be set up: a test that shows one window.
        guard app.desktop != nil else { return }
        if !model.isFinished {
            model.desk.startWhereAKeyIs()
            present()
        } else if model.needsPerson { present() }
        // A permission can be taken away at any time. macOS reports one of the two; the other shows when a task ends.
        listener = Task { [weak self] in for await _ in Permissions.controlChanges() { self?.comeBackIfNeeded() } }
        follow({ [app] in app.session.state }) { [weak self] state in
            guard let self else { return }
            let before = model.trial
            model.follow(state)
            if before != model.trial { present() }
            if case .failed = state.phase { comeBackIfNeeded() } else if state.ending != nil, !state.hasTask { comeBackIfNeeded() }
        }
        follow({ [model] in model.trial }) { [weak self] trial in
            // Our window would lie over what the agent has to click.
            if case .running = trial { self?.window?.orderOut(nil); self?.app.show(.bar) }
        }
        // The person was in System Settings. Whatever is next is here.
        follow({ [model] in [model.control != .none, model.screen] }) { [weak self] now in
            if now.contains(true), self?.window?.isVisible == true { self?.present() }
        }
    }

    func show(_ place: AppPlace) -> Bool {
        guard place == .setup else { return false }
        model.refresh()
        present()
        return true
    }

    private func comeBackIfNeeded() {
        model.refresh()
        if model.isFinished, model.needsPerson, window?.isVisible != true { present() }
    }

    private func present() {
        let window = window ?? make()
        self.window = window
        // An app without a Dock icon has no menu of its own, and without one ⌘V does nothing.
        if NSApp.mainMenu == nil { NSApp.mainMenu = Self.editMenu() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // macOS may decide not to activate us. On the first run the window then opened behind another, and nothing seemed to happen.
        window.orderFrontRegardless()
        // Otherwise the first step wears the focus ring, as if it had been chosen. A key field takes the focus by itself.
        if model.step != .model { window.makeFirstResponder(nil) }
    }

    private func make() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        let view = NSHostingController(rootView: SetupView(model: model) { [weak self] in self?.window?.close() })
        view.safeAreaRegions = [] // the title bar lies over our own ground and takes no room
        window.contentViewController = view
        window.title = "Set Up \(Brand.name)" // for VoiceOver and Mission Control
        (window.titlebarAppearsTransparent, window.titleVisibility, window.isMovableByWindowBackground) = (true, .hidden, true)
        window.isReleasedWhenClosed = false
        // A closed window must not go on asking macOS for its permissions every second.
        closing = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.forgetWindow() }
        }
        window.setContentSize(SetupView.size)
        // Left of the middle, so that System Settings and the boxes of macOS leave it readable.
        if let area = NSScreen.main?.visibleFrame { window.setFrameOrigin(NSPoint(x: area.minX + max(20, (area.width - SetupView.size.width) / 6), y: area.midY - window.frame.height / 2)) }
        return window
    }

    private func forgetWindow() {
        closing.map(NotificationCenter.default.removeObserver)
        (closing, window) = (nil, nil)
    }

    private static func editMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit"), item = NSMenuItem(), bar = NSMenu()
        for (title, action, key) in [("Cut", #selector(NSText.cut), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste), "v"), ("Select All", #selector(NSText.selectAll), "a")] {
            edit.addItem(withTitle: title, action: action, keyEquivalent: key)
        }
        item.submenu = edit
        bar.addItem(NSMenuItem())
        bar.addItem(item)
        return bar
    }
}

/// Calls `change` whenever what `value` reads becomes something else. For the owners of windows; views do this by themselves.
@MainActor func follow<T: Equatable & Sendable>(_ value: @escaping @MainActor () -> T, _ change: @escaping @MainActor (T) -> Void) { follow(value, change, after: value()) }

@MainActor private func follow<T: Equatable & Sendable>(_ value: @escaping @MainActor () -> T, _ change: @escaping @MainActor (T) -> Void, after old: T) {
    withObservationTracking { _ = value() } onChange: {
        Task { @MainActor in
            let new = value()
            if new != old { change(new) }
            follow(value, change, after: new)
        }
    }
}
