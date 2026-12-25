import AppKit
import OpenDiveCore
import Synchronization

/// Names of displays, as in System Settings. AppKit only tells them on the main thread, and a look must not wait for that,
/// so they are kept and brought up to date whenever displays change.
final class DisplayNames: Sendable {
    static let shared = DisplayNames()
    private let names = Mutex<[CGDirectDisplayID: String]>([:])

    private init() {
        DispatchQueue.main.async { _ = self.update() }
        _ = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in MainActor.assumeIsolated { _ = self.update() } }
    }

    subscript(id: CGDirectDisplayID) -> String? { names.withLock { $0[id] } }

    func add(_ id: CGDirectDisplayID, _ name: String) { names.withLock { $0[id] = name } }

    @MainActor func update() -> [String] {
        let all = NSScreen.screens.compactMap { screen in (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { ($0, screen.localizedName) } }
        names.withLock { $0 = Dictionary(all) { a, _ in a } }
        return all.map(\.1)
    }
}

/// What settings offers to choose from.
public enum Screens {
    /// The displays that are connected, by name.
    @MainActor public static var displays: [String] { DisplayNames.shared.update() }

    /// The host that a typed site stands for, or nil when it is none.
    public static func site(_ typed: String) -> String? { ViewingRules.host(typed).flatMap { $0.contains(".") || $0 == "localhost" ? $0 : nil } }

    public struct Window: Sendable, Hashable, Identifiable {
        public var id: UInt32, app: String, title: String
    }

    /// Ordinary windows of other apps, front to back. Titles need the permission to record the screen.
    public static func windows() -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0, let id = info[kCGWindowNumber as String] as? UInt32, let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(),
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary), frame.width > 60, frame.height > 60 else { return nil }
            return Window(id: id, app: info[kCGWindowOwnerName as String] as? String ?? "?", title: info[kCGWindowName as String] as? String ?? "")
        }
    }
}
