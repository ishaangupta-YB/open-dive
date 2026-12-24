import AppKit

// A test app with one scene per launch: `OpenDiveFixture <scene> [arguments]`. Scenes log what really
// happened to them, one line each, so tests can compare it with what the agent believes.

typealias Scene = @MainActor (_ arguments: [String]) -> Void

@MainActor let scenes: [String: Scene] = [["conformance": conformanceScene], perceptionScenes, controlScenes, taskScenes]
    .reduce(into: [:]) { $0.merge($1) { _, _ in fatalError("two scenes share a name") } }

/// Unbuffered, because the reader is waiting for it.
func log(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }

/// Kept alive for the life of the process: AppKit holds targets weakly.
@MainActor var retained: [AnyObject] = []

final class Handler: NSObject {
    private let run: @MainActor () -> Void
    init(_ run: @escaping @MainActor () -> Void) { self.run = run }
    @MainActor @objc func fire() { run() }
}

@MainActor func button(_ title: String, _ run: @escaping @MainActor () -> Void) -> NSButton {
    let handler = Handler(run)
    retained.append(handler)
    return NSButton(title: title, target: handler, action: #selector(Handler.fire))
}

@MainActor @discardableResult func window(_ title: String, _ views: [NSView], size: NSSize = NSSize(width: 480, height: 420)) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    let stack = NSStackView(views: views)
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
    window.title = title
    window.contentView = stack
    window.isReleasedWhenClosed = false
    window.center()
    window.makeKeyAndOrderFront(nil)
    retained.append(window)
    return window
}

final class Launch: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard let name = arguments.first, let scene = scenes[name] else {
            FileHandle.standardError.write(Data("usage: OpenDiveFixture <\(scenes.keys.sorted().joined(separator: "|"))>\n".utf8))
            exit(2)
        }
        // Without a menu, ⌘A and other editing shortcuts do nothing.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        let bar = NSMenu()
        for menu in [NSMenu(title: "Fixture"), edit] {
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
        }
        NSApp.mainMenu = bar
        scene(Array(arguments.dropFirst()))
        NSApp.activate(ignoringOtherApps: true)
    }
}

let application = NSApplication.shared
application.setActivationPolicy(.regular)
let launch = Launch()
application.delegate = launch
application.run()
