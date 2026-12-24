import AppKit
import ApplicationServices
import OpenDiveCore

/// Drives the Mac: accessibility first, synthetic input when that is not possible. Seeing is done by
/// `Perception`; this decides how to act and proves the target is still there.
public actor MacDesktop: DesktopDriver {
    /// Never read, captured or controlled.
    public static let defaultExclusions: Set<String> = [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password", "com.bitwarden.desktop",
    ]

    private let queue = DispatchSerialQueue(label: "control", qos: .userInteractive)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private nonisolated let input = InputPoster()
    private nonisolated let perception: Perception
    private let excluded: Set<String>

    public init(excluded: Set<String> = MacDesktop.defaultExclusions) {
        self.excluded = excluded
        perception = Perception(excluded: excluded)
    }

    /// Outside the actor on purpose: it must work while an accessibility call is stuck.
    public nonisolated func releaseAll() async { input.releaseAll() }

    public nonisolated func observe(_ detail: ObservationDetail) async throws -> Snapshot { try await perception.observe(detail) }
    public nonisolated func fingerprint() async throws -> Fingerprint? { try await perception.fingerprint() }

    public func perform(_ action: Action, in snapshot: Snapshot) async throws {
        try Task.checkCancellation()
        try await input.inRound { try await act(action, in: snapshot) }
    }

    private func act(_ action: Action, in snapshot: Snapshot) async throws {
        switch action {
        case .click(let target, let button, let count, let modifiers):
            if case .element(let id) = target, button == .left, count == 1, modifiers.isEmpty, try await press(handle(id)) { return }
            try input.click(at: point(target, in: snapshot), button: CGMouseButton(button), count: count, flags: CGEventFlags(modifiers))
        case .hover(let target): try input.move(to: point(target, in: snapshot))
        case .drag(let a, let b): try await input.drag(from: point(a, in: snapshot), to: point(b, in: snapshot))
        case .scroll(let target, let dx, let dy): try input.scroll(at: point(target, in: snapshot), dx: dx, dy: dy)
        case .type(let text, let target):
            if let target { try await focus(target, in: snapshot) }
            try await input.type(text)
        case .setValue(let id, let text):
            let field = try await handle(id)
            try input.checkRound()
            let error = AXUIElementSetAttributeValue(field, "AXValue" as CFString, text as CFString)
            guard error == .success else { throw DriverError.unsupported("this field cannot be set directly") }
        case .key(let key, let modifiers):
            guard let code = await KeyboardLayout.code(for: key) else { throw DriverError.unsupported("no key for \(key.name)") }
            try input.key(code, flags: CGEventFlags(modifiers))
        case .openApp(let name): try await open(name)
        case .openURL(let url): guard NSWorkspace.shared.open(url) else { throw DriverError.unsupported("could not open the link") }
        case .wait(let ms): try await Task.sleep(for: .milliseconds(min(max(ms, 0), 10_000)))
        }
    }

    private func handle(_ id: ElementID) async throws -> AXUIElement { try await perception.handle(id).ref }

    private func press(_ e: AXUIElement) throws -> Bool {
        var names: CFArray?
        guard AXUIElementCopyActionNames(e, &names) == .success, (names as? [String])?.contains("AXPress") == true else { return false }
        try input.checkRound()
        let error = AXUIElementPerformAction(e, "AXPress" as CFString)
        // A button that opens a modal dialog answers late. It was pressed; pressing again would be worse.
        return error == .success || error == .cannotComplete
    }

    private func focus(_ target: Target, in snapshot: Snapshot) async throws {
        if case .element(let id) = target {
            let e = try await handle(id)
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
