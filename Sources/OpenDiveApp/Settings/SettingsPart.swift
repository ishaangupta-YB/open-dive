import AppKit
import OpenDiveCore
import SwiftUI

final class SettingsPart: AppPart {
    private let app: AppContext
    /// One desk for both windows, so that a key tested in setup counts here at once.
    private(set) lazy var model = SettingsModel(app, desk: app.parts.lazy.compactMap { ($0 as? OnboardingPart)?.model.desk }.first)
    private(set) var window: NSWindow?

    init(_ app: AppContext) { self.app = app }
    func launch() {}

    func show(_ place: AppPlace) -> Bool {
        guard case .settings(let page) = place else { return false }
        let window = window ?? make()
        self.window = window
        model.page = page
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // macOS may refuse to make us the active app. The window still has to be seen.
        window.orderFrontRegardless()
        // Otherwise the first page wears the focus ring, as if somebody had come by keyboard.
        window.makeFirstResponder(nil)
        return true
    }

    private func make() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        let view = NSHostingController(rootView: SettingsView(model: model))
        view.safeAreaRegions = []
        window.contentViewController = view
        (window.titlebarAppearsTransparent, window.titleVisibility, window.isMovableByWindowBackground) = (true, .hidden, true)
        window.title = "\(Brand.name) Settings"
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 740, height: 560))
        window.contentMinSize = NSSize(width: 640, height: 420)
        window.center()
        return window
    }
}
