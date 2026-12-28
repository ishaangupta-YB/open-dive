import AppKit
import OpenDiveCore
import SwiftUI

final class SettingsPart: AppPart {
    private let app: AppContext
    /// One desk for both windows, so that a key tested in setup counts here at once.
    private(set) lazy var model = SettingsModel(app, desk: app.parts.lazy.compactMap { ($0 as? OnboardingPart)?.model.desk }.first)
    /// The settings, and the window that opens with the app.
    private(set) var window: NSWindow?, main: NSWindow?

    init(_ app: AppContext) { self.app = app }
    func launch() {}

    func show(_ place: AppPlace) -> Bool {
        let window: NSWindow
        switch place {
        case .settings(let page):
            window = self.window ?? make("\(Brand.name) Settings", SettingsView(model: model), NSSize(width: 780, height: 580))
            (self.window, model.page) = (window, page)
        case .main(let page):
            window = main ?? make(Brand.name, MainView(model: model), NSSize(width: 740, height: 540))
            (main, model.mainPage) = (window, page)
        default: return false
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // macOS may refuse to make us the active app. The window still has to be seen.
        window.orderFrontRegardless()
        // Otherwise the first page wears the focus ring, as if somebody had come by keyboard.
        window.makeFirstResponder(nil)
        return true
    }

    private func make(_ title: String, _ content: some View, _ size: NSSize) -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        let view = NSHostingController(rootView: content)
        view.safeAreaRegions = []
        window.contentViewController = view
        (window.titlebarAppearsTransparent, window.titleVisibility, window.isMovableByWindowBackground) = (true, .hidden, true)
        window.title = title
        window.isReleasedWhenClosed = false
        window.setContentSize(size)
        window.contentMinSize = NSSize(width: 660, height: 420)
        window.center()
        return window
    }
}
