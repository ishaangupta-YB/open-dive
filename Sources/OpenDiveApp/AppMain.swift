import AppKit
import OpenDiveCore
import OpenDiveMac
import SwiftUI

// App shell: menu bar item plus the floating command bar. Phase 2 connects it to a running task.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var bar: NSPanel?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "cursorarrow.rays", accessibilityDescription: Brand.name)
        let menu = NSMenu()
        menu.addItem(withTitle: "Show Command Bar", action: #selector(showBar), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit \(Brand.name)", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
        showBar()
    }

    @objc private func showBar() {
        let panel = bar ?? makeBar()
        bar = panel
        if let screen = NSScreen.main {
            let area = screen.visibleFrame // already below the menu bar and notch
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2, y: area.maxY - panel.frame.height - 8))
        }
        panel.orderFrontRegardless()
    }

    private func makeBar() -> NSPanel {
        let panel = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 56), styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.contentView = NSHostingView(rootView: CommandBar())
        return panel
    }
}

/// Borderless panels refuse the keyboard by default.
final class KeyablePanel: NSPanel { override var canBecomeKey: Bool { true } }

struct CommandBar: View {
    @State private var text = ""
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "cursorarrow.rays").font(.system(size: 18, weight: .medium)).foregroundStyle(.tint)
            TextField("What should I do?", text: $text).textFieldStyle(.plain).font(.system(size: 16))
            if Permissions.accessibility != .full || !Permissions.screenRecording {
                Label("Permissions needed", systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 18).frame(width: 520, height: 56)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Where the app starts. The launcher calls it and does nothing else.
public enum AppMain {
    @MainActor private static var delegate: AppDelegate?

    @MainActor public static func run() {
        let app = NSApplication.shared, delegate = AppDelegate()
        Self.delegate = delegate // AppKit does not keep it
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
