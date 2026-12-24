import AppKit
import ApplicationServices
import OpenDiveCore

/// Drives the Mac: accessibility first, synthetic input when that is not possible.
///
/// Runs on its own queue because accessibility calls block until the other app answers.
public actor MacDesktop: DesktopDriver {
    /// Never read, captured or controlled.
    public static let defaultExclusions: Set<String> = [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password", "com.bitwarden.desktop",
    ]

    private let queue = DispatchSerialQueue(label: "desktop", qos: .userInteractive)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private nonisolated let input = InputPoster()
    private let excluded: Set<String>
    private let capture: ScreenCapture
    private var generation = 0
    /// Accessibility handles for the last few snapshots, so an ID can be turned back into an element.
    private var handles: [Int: [AXHandle]] = [:]

    public init(excluded: Set<String> = MacDesktop.defaultExclusions) {
        self.excluded = excluded
        capture = ScreenCapture(excluded: excluded)
        // A hung app must not hang us. The default is six seconds.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)
    }

    /// Outside the actor on purpose: it must work while an accessibility call is stuck.
    public nonisolated func releaseAll() async { input.releaseAll() }

    public func observe(_ detail: ObservationDetail) async throws -> Snapshot {
        guard Permissions.accessibility != .none else { throw DriverError.permissionLost("Accessibility") }
        guard let front = NSWorkspace.shared.frontmostApplication else { throw DriverError.unsupported("no app in front") }
        let bundleID = front.bundleIdentifier ?? "pid.\(front.processIdentifier)"
        generation += 1
        var app = AppInfo(bundleID: bundleID, name: front.localizedName ?? bundleID)
        guard !excluded.contains(bundleID) else { return Snapshot(generation: generation, app: app, elements: []) }

        let axApp = AXUIElementCreateApplication(front.processIdentifier)
        let window = AXTree.element(axApp, "AXFocusedWindow")
        let tree = try AXTree.read(window ?? axApp, generation: generation)
        app.windowTitle = window.flatMap { AXTree.copy($0, "AXTitle") as? String } ?? ""
        app.url = tree.url
        handles[generation] = tree.handles
        handles[generation - 4] = nil

        var snapshot = Snapshot(generation: generation, app: app, elements: tree.elements)
        if detail == .full {
            let secure = tree.elements.filter(\.isSecure)
            guard secure.allSatisfy({ $0.frame != nil }) else { return snapshot } // cannot mask it, so do not send it
            let focus = tree.elements.first { $0.role == "Window" }?.frame ?? tree.elements.compactMap(\.frame).first
            snapshot.screenshot = try await capture.capture(around: focus, masks: secure.compactMap(\.frame))
        }
        return snapshot
    }

    public func perform(_ action: Action, in snapshot: Snapshot) async throws {
        try Task.checkCancellation()
        switch action {
        case .click(let target, let button, let count, let modifiers):
            if case .element(let id) = target, button == .left, count == 1, modifiers.isEmpty, try press(handle(id)) { return }
            try input.click(at: point(target, in: snapshot), button: CGMouseButton(button), count: count, flags: CGEventFlags(modifiers))
        case .drag(let a, let b): try await input.drag(from: point(a, in: snapshot), to: point(b, in: snapshot))
        case .scroll(let target, let dx, let dy): try input.scroll(at: point(target, in: snapshot), dx: dx, dy: dy)
        case .type(let text, let target):
            if let target { try await focus(target, in: snapshot) }
            try await input.type(text)
        case .setValue(let id, let text):
            let error = try AXUIElementSetAttributeValue(handle(id), "AXValue" as CFString, text as CFString)
            guard error == .success else { throw DriverError.unsupported("this field cannot be set directly") }
        case .key(let key, let modifiers):
            guard let code = await KeyboardLayout.code(for: key) else { throw DriverError.unsupported("no key for \(key.name)") }
            try input.key(code, flags: CGEventFlags(modifiers))
        case .openApp(let name): try await open(name)
        case .openURL(let url): guard NSWorkspace.shared.open(url) else { throw DriverError.unsupported("could not open the link") }
        case .wait(let ms): try await Task.sleep(for: .milliseconds(min(max(ms, 0), 10_000)))
        }
    }

    private func handle(_ id: ElementID) throws -> AXUIElement {
        guard let list = handles[id.generation], let h = list[safe: id.index] else { throw DriverError.staleElement(id) }
        return h.ref
    }

    private func press(_ e: AXUIElement) -> Bool {
        var names: CFArray?
        guard AXUIElementCopyActionNames(e, &names) == .success, (names as? [String])?.contains("AXPress") == true else { return false }
        let error = AXUIElementPerformAction(e, "AXPress" as CFString)
        // A button that opens a modal dialog answers late. It was pressed; pressing again would be worse.
        return error == .success || error == .cannotComplete
    }

    private func focus(_ target: Target, in snapshot: Snapshot) async throws {
        if case .element(let id) = target {
            let e = try handle(id)
            if AXTree.copy(e, "AXFocused") as? Bool == true { return }
            if AXUIElementSetAttributeValue(e, "AXFocused" as CFString, true as CFBoolean) == .success,
               AXTree.copy(e, "AXFocused") as? Bool == true { return }
        }
        try input.click(at: point(target, in: snapshot), button: .left, count: 1, flags: [])
        try await Task.sleep(for: .milliseconds(50))
    }

    private func point(_ target: Target, in snapshot: Snapshot) throws -> CGPoint {
        switch target {
        case .point(let p): return CGPoint(x: p.x, y: p.y)
        case .element(let id):
            guard let frame = snapshot.element(id)?.frame, !frame.size.isEmpty else { throw DriverError.noSuchTarget }
            return CGPoint(x: frame.center.x, y: frame.center.y)
        }
    }

    private func open(_ name: String) async throws {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: name) ?? Self.findApp(named: name) else { throw DriverError.appNotFound(name) }
        if let id = Bundle(url: url)?.bundleIdentifier, excluded.contains(id) { throw DriverError.unsupported("\(name) is off limits") }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try await workspace.openApplication(at: url, configuration: config)
    }

    private static func findApp(named name: String) -> URL? {
        let wanted = name.lowercased().replacingOccurrences(of: ".app", with: "")
        let folders = ["/Applications", "/System/Applications", "/System/Applications/Utilities", NSHomeDirectory() + "/Applications",
                       "/System/Library/CoreServices"]
        for folder in folders {
            let items = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            if let hit = items.first(where: { $0.lowercased() == wanted + ".app" }) { return URL(filePath: folder).appending(path: hit) }
        }
        return nil
    }
}

extension CGMouseButton {
    init(_ b: MouseButton) { self = switch b { case .left: .left; case .right: .right; case .middle: .center } }
}
