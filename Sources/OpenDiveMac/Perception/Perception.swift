import AppKit
import ApplicationServices
import OpenDiveCore

/// Everything the agent knows about the screen: which app is in front, its elements and its pixels.
///
/// Runs on its own queue because accessibility calls block until the other app answers. Control has a
/// different queue, so a slow read never delays a stop.
actor Perception {
    private let queue = DispatchSerialQueue(label: "perception", qos: .userInteractive)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let excluded: Set<String>
    private let capture: ScreenCapture
    private var generation = 0
    /// Accessibility handles for the last few snapshots, so an ID can be turned back into an element.
    private var handles: [Int: [AXHandle]] = [:]

    init(excluded: Set<String>) {
        self.excluded = excluded
        capture = ScreenCapture(excluded: excluded)
        // A hung app must not hang us. The default is six seconds.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 1)
    }

    /// The live element behind an ID, for acting on it.
    func handle(_ id: ElementID) throws(DriverError) -> AXHandle {
        guard let list = handles[id.generation], let h = list[safe: id.index] else { throw .staleElement(id) }
        return h
    }

    func fingerprint() async throws -> Fingerprint? { nil }

    func observe(_ detail: ObservationDetail) async throws -> Snapshot {
        guard Permissions.accessibility != .none else { throw DriverError.permissionLost("Accessibility") }
        guard let front = NSWorkspace.shared.frontmostApplication else { throw DriverError.unsupported("no app in front") }
        let bundleID = front.bundleIdentifier ?? "pid.\(front.processIdentifier)"
        generation += 1
        let mine = generation
        var app = AppInfo(bundleID: bundleID, name: front.localizedName ?? bundleID, processID: front.processIdentifier)
        guard !excluded.contains(bundleID) else { return Snapshot(generation: mine, app: app, elements: []) }

        let axApp = AXUIElementCreateApplication(front.processIdentifier)
        let window = AXTree.element(axApp, "AXFocusedWindow")
        let tree = try AXTree.read(window ?? axApp, generation: mine)
        app.windowTitle = window.flatMap { AXTree.copy($0, "AXTitle") as? String } ?? ""
        app.url = tree.url
        handles[mine] = tree.handles
        handles[mine - 4] = nil

        var snapshot = Snapshot(generation: mine, app: app, elements: tree.elements)
        if case .full(let limits) = detail {
            let secure = tree.elements.filter(\.isSecure)
            guard secure.allSatisfy({ $0.frame != nil }) else {
                snapshot.notes.append("the screenshot is withheld because a password field could not be located")
                return snapshot
            }
            let focus = tree.elements.first { $0.role == "Window" }?.frame ?? tree.elements.compactMap(\.frame).first
            snapshot.screenshot = try await capture.capture(around: focus, masks: secure.compactMap(\.frame), limits: limits)
        }
        return snapshot
    }
}
