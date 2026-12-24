import AppKit
import ApplicationServices
import Carbon.HIToolbox
import OpenDiveCore
import Synchronization

/// Everything the agent knows about the screen: which app is in front, its elements and its pixels.
///
/// Runs on its own queue because accessibility calls block until the other app answers. Control has a
/// different queue, so a slow read never delays a stop.
actor Perception {
    private let queue = DispatchSerialQueue(label: "perception", qos: .userInteractive)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let excluded: Set<String>
    /// Single windows the person does not want seen.
    private var excludedWindows: Set<UInt32> = []
    let capture = ScreenCapture()
    private var web = WebAccess()
    private var generation = 0
    /// Accessibility handles for the last few snapshots, so an ID can be turned back into an element.
    private var handles: [Int: [AXHandle]] = [:]
    private var last: Scene?
    private var privacy: [pid_t: Bool] = [:]
    /// Text that the last picture proved invisible. Readings without a picture leave it out too, so that the
    /// same screen is described in the same way.
    private var unseen: Set<Text> = []
    private struct Text: Hashable { var handle: AXHandle, label: String, frame: Rect<ScreenSpace>? }

    init(excluded: Set<String>) {
        self.excluded = excluded
        // A hung app must not hang us. The default is six seconds.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
        stopCaptureWhenTheScreenGoesAway()
    }

    /// The live element behind an ID, for acting on it.
    func handle(_ id: ElementID) throws(DriverError) -> AXHandle {
        guard let list = handles[id.generation], let h = list[safe: id.index] else { throw .staleElement(id) }
        return h
    }

    func exclude(windows: Set<UInt32>) { excludedWindows = windows }

    /// Ends the capture without waiting for it.
    nonisolated func release() { Task { await capture.stop() } }

    /// The app that gets the keyboard, and its window. `NSWorkspace` only notices a switch when the main run
    /// loop turns, so it is asked last.
    nonisolated static func front() -> (processID: pid_t, windowID: UInt32)? {
        guard let pid = frontProcess() else { return nil }
        let window = AXTree.element(AXUIElementCreateApplication(pid), "AXFocusedWindow")
        return (pid, window.map { WindowServer.number(of: $0, processID: pid, in: WindowServer.windows()) } ?? 0)
    }

    private nonisolated static func frontProcess() -> pid_t? {
        var pid: pid_t = 0
        if let app = AXTree.element(AXUIElementCreateSystemWide(), "AXFocusedApplication"), AXUIElementGetPid(app, &pid) == .success { return pid }
        // When the last app quits, nothing has the keyboard, and the desktop is what a person sees.
        return NSWorkspace.shared.frontmostApplication.flatMap { $0.isTerminated ? nil : $0.processIdentifier }
            ?? NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier
    }

    // MARK: Looking

    func observe(_ detail: ObservationDetail) async throws -> Snapshot {
        var scene = try look()
        var shot: Screenshot?
        if case .full(let limits) = detail, !scene.isPrivate {
            do {
                let picture: Picture
                (scene, picture) = try await photograph(scene, limits: limits)
                unseen = Set(scene.tree.elements.filter { $0.role == "StaticText" && !$0.isFocused && $0.frame.map(picture.isFlat) ?? false }.map { text($0, in: scene) })
                let t = Moment.now
                shot = picture.screenshot()
                print("TRACE total=\((Moment.now.nanoseconds - scene.start.nanoseconds) / 100_000) jpeg=\((Moment.now.nanoseconds - t.nanoseconds) / 100_000)")
            } catch let error as Withheld { scene.notes.append("There is no screenshot: \(error.reason).")
            } catch is CaptureError { scene.notes.append("There is no screenshot: the screen could not be captured.") }
        }
        if !unseen.isEmpty {
            let visible = scene.tree.elements.filter { $0.role != "StaticText" || !unseen.contains(text($0, in: scene)) }
            if visible.count < scene.tree.elements.count { scene.tree.hasHidden = true }
            scene.tree.elements = visible
        }
        last = scene
        handles[scene.generation] = scene.tree.handles
        for old in handles.keys.sorted().dropLast(4) { handles[old] = nil }
        if scene.tree.hasHidden { scene.notes.append("Elements that are scrolled out of view, covered or invisible are not listed.") }
        return Snapshot(generation: scene.generation, app: scene.app, elements: scene.tree.elements, screenshot: shot,
                        isSecureInputActive: IsSecureEventInputEnabled(), notes: scene.notes)
    }

    private func text(_ e: UIElement, in scene: Scene) -> Text { Text(handle: scene.tree.handles[e.id.index], label: e.label, frame: e.frame) }

    func fingerprint() async throws -> Fingerprint? {
        guard let front = Self.front() else { return nil }
        var scene = last
        if scene?.app.processID != front.processID || scene?.app.windowID != front.windowID || scene.map({ $0.end + 1_000 < .now }) ?? true { scene = try look() }
        guard let scene, !scene.isPrivate, let area = scene.window else { return nil }
        do {
            let picture = try await photograph(scene, limits: nil, settles: false).1
            guard let visible = area.intersection(picture.viewport.screen) else { return nil }
            let columns = min(max(Int(visible.size.width / 24), 1), 80), rows = min(max(Int(visible.size.height / 24), 1), 80)
            return picture.brightness(of: visible, columns: columns, rows: rows).flatMap { Fingerprint(area: visible, columns: columns, rows: rows, cells: $0) }
        } catch is Withheld { return nil } catch is CaptureError { return nil }
    }

    /// One reading of the app in front, and of what lies around its window.
    private struct Scene {
        var generation: Int, app: AppInfo, tree = AXTree.Tree(), window: Rect<ScreenSpace>? = nil
        var windows: [ScreenWindow] = []
        /// Private apps with something on screen.
        var hidden: Set<pid_t> = []
        var isPrivate = false
        var notes: [String] = []
        var start = Moment.now, end = Moment.now

        func matches(_ other: Scene) -> Bool {
            app == other.app && tree.elements.count == other.tree.elements.count && zip(tree.elements, other.tree.elements).allSatisfy {
                var b = $1
                b.id = $0.id
                return $0 == b
            }
        }
    }

    private func look() throws -> Scene {
        guard Permissions.accessibility != .none else { throw DriverError.permissionLost("Accessibility") }
        guard let pid = Self.frontProcess(), let running = NSRunningApplication(processIdentifier: pid) else { throw DriverError.unsupported("no app in front") }
        generation += 1
        let bundleID = running.bundleIdentifier ?? "pid.\(pid)"
        var scene = Scene(generation: generation, app: AppInfo(bundleID: bundleID, name: running.localizedName ?? bundleID, processID: pid))
        scene.windows = WindowServer.windows()
        scene.hidden = Set(scene.windows.map(\.processID)).filter(isPrivate)
        privacy = privacy.filter { entry in scene.windows.contains { $0.processID == entry.key } }

        let app = AXUIElementCreateApplication(pid)
        let window = isPrivate(pid) ? nil : AXTree.element(app, "AXFocusedWindow") ?? AXTree.element(app, "AXMainWindow")
        if let window { scene.app.windowID = WindowServer.number(of: window, processID: pid, in: scene.windows) }
        guard !isPrivate(pid), !excludedWindows.contains(scene.app.windowID) else {
            scene.isPrivate = true
            scene.notes.append("This app is private. It cannot be read or shown.")
            return scene
        }
        if let window { scene.app.windowTitle = AXTree.copy(window, "AXTitle") as? String ?? "" }
        // Without a window, whatever the app has: the desktop, for one.
        let roots = [window ?? app, AXTree.element(app, "AXMenuBar")].compactMap { $0 }
        scene.tree = try AXTree.read(roots, focused: AXTree.element(app, "AXFocusedUIElement"), for: .elements(generation: generation),
                                     windows: scene.windows, displays: WindowServer.displays().map(\.frame))
        scene.app.url = scene.tree.url
        scene.window = scene.windows.first { $0.id == scene.app.windowID }?.frame ?? window.flatMap(AXTree.frame)
        scene.end = .now
        if !scene.tree.isComplete {
            scene.notes.append(scene.tree.elements.isEmpty ? "The app is not answering." : "Only part of the window could be read.")
        }
        if web.isWaiting(for: running, hasWebContent: scene.tree.hasWebContent) {
            scene.notes.append("The page's elements are not available yet. Use the screenshot, or wait and look again.")
        }
        return scene
    }

    private func isPrivate(_ pid: pid_t) -> Bool {
        if let known = privacy[pid] { return known }
        if pid == getpid() { return true }
        // An app that has only just started may not be registered yet, so that answer is not kept.
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        let answer = app.bundleIdentifier.map { Exclusions.contains($0) || excluded.contains($0) } ?? false
        privacy[pid] = answer
        return answer
    }

    // MARK: Pictures

    /// Why a picture must not leave this process.
    private struct Withheld: Error { var reason: String }

    /// Takes a picture that shows the same moment as the elements, with every secret painted over.
    ///
    /// When something was redrawn in between, both are taken again: once for ordinary windows, and until
    /// the screen is calm when there is a password field, because an animation shows it where
    /// accessibility says it no longer is.
    private func photograph(_ first: Scene, limits: ImageLimits?, settles: Bool = true) async throws -> (Scene, Picture) {
        var scene = first, attempt = 0
        let asked = Moment.now
        guard let display = WindowServer.display(showing: scene.window) else { throw CaptureError.noFrame }
        while true {
            let known = scene
            async let others = passwordsBehind(known, on: display.frame)
            // A refresh is composed up to one frame before it is shown.
            let after = (!settles ? asked : scene.tree.secure.isEmpty ? scene.start : scene.end) + 17
            let frame = try await capture.frame(of: display.id, area: display.frame, limits: limits, hiding: scene.hidden, windows: excludedWindows, after: after)
            let behind = await others
            let input = try secureInput(in: scene)
            print("TRACE look=\((scene.end.nanoseconds - scene.start.nanoseconds) / 100_000) frame=\((Moment.now.nanoseconds - scene.end.nanoseconds) / 100_000) attempt=\(attempt) changes=\(frame.changes(since: known.start).map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.size.width))x\(Int($0.size.height))" }.prefix(6))")

            let secrets = scene.tree.secure.map(\.frame) + behind.fields + input.map(Optional.some)
            guard scene.tree.isComplete else { throw Withheld(reason: "the window could not be checked for password fields") }
            let masks = try secrets.map { frame in
                guard let frame else { throw Withheld(reason: "a password field could not be located") }
                return frame
            }
            // The blinking cursor inside a password field is not a movement.
            let changes = frame.changes(since: known.start).filter { area in !masks.contains { $0.union($0, margin: 8).contains(area) } }
            let isCalm = changes.allSatisfy { area in masks.isEmpty && scene.window.map { area.intersection($0) == nil } ?? false }
            var next = scene, moved: [Rect<ScreenSpace>] = []
            if !isCalm {
                if settles || !masks.isEmpty { next = try look() }
                attempt += 1
                let isDone = settles ? (masks.isEmpty && (attempt > 1 || next.matches(scene))) || Moment.now > first.start + 600 : true
                guard isDone, next.app.isSameWindow(as: scene.app) else {
                    if attempt > 40 { throw Withheld(reason: "the screen keeps changing") }
                    scene = next
                    continue
                }
                moved = try Self.sweep(scene.tree.secure, next.tree.secure)
            }
            // Something private may have come up after the capture began.
            let now = WindowServer.windows()
            guard Set(now.map(\.processID)).filter(isPrivate).isSubset(of: scene.hidden) else {
                scene = try look()
                attempt += 1
                if attempt > 40 { throw Withheld(reason: "the screen keeps changing") }
                continue
            }
            guard let picture = Picture(frame) else { throw CaptureError.noFrame }
            for area in masks + moved { picture.cover(area) }
            for (i, window) in now.enumerated() where behind.unread.contains(window.id) || scene.hidden.contains(window.processID) || excludedWindows.contains(window.id) {
                picture.cover(window.frame, behind: now[..<i].filter { $0.hidesWhatIsBehind && !scene.hidden.contains($0.processID) }.map(\.frame), gray: 0.5)
            }
            return (next, picture)
        }
    }

    /// Everywhere a field can have been between two readings, including past a turning point.
    private static func sweep(_ a: [AXTree.SecureField], _ b: [AXTree.SecureField]) throws -> [Rect<ScreenSpace>] {
        let old = Dictionary(a.map { ($0.handle, $0.frame) }) { x, _ in x }
        return try b.map { field in
            guard let now = field.frame else { throw Withheld(reason: "a password field could not be located") }
            guard let was = old[field.handle] ?? nil else { return now }
            return now.union(was, margin: max(abs(now.minX - was.minX), abs(now.minY - was.minY)))
        }
    }

    /// Password fields in the other visible windows. A window that cannot be checked in time is not shown.
    private nonisolated func passwordsBehind(_ scene: Scene, on display: Rect<ScreenSpace>) async -> (fields: [Rect<ScreenSpace>?], unread: Set<UInt32>) {
        let displays = WindowServer.displays().map(\.frame)
        let others = scene.windows.enumerated().filter { i, w in
            (0...8).contains(w.layer) && w.id != scene.app.windowID && !scene.hidden.contains(w.processID) && w.frame.intersection(display).map { seen in
                !scene.windows[..<i].contains { $0.hidesWhatIsBehind && $0.frame.contains(seen) }
            } ?? false
        }.map(\.element)
        guard !others.isEmpty else { return ([], []) }
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInteractive).async {
                let found = Mutex<(fields: [Rect<ScreenSpace>?], unread: Set<UInt32>)>(([], []))
                DispatchQueue.concurrentPerform(iterations: others.count) { i in
                    let window = others[i]
                    let list = AXTree.copy(AXUIElementCreateApplication(window.processID), "AXWindows") as? [AXUIElement] ?? []
                    // A window that accessibility does not know has no field it could tell us about.
                    guard let match = list.first(where: { WindowServer.number(of: $0, processID: window.processID, in: scene.windows) == window.id }) else { return }
                    let tree = try? AXTree.read([match], for: .passwords, windows: scene.windows, displays: displays, budget: 100)
                    found.withLock { f in
                        if let tree, tree.isComplete { f.fields += tree.secure.map(\.frame) } else { f.unread.insert(window.id) }
                    }
                }
                done.resume(returning: found.withLock { $0 })
            }
        }
    }

    /// macOS knows when any process is reading a password. Its field has to be found, wherever it is.
    private func secureInput(in scene: Scene) throws -> [Rect<ScreenSpace>] {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any] ?? [:]
        guard session["CGSSessionScreenIsLocked"] as? Bool != true else { throw Withheld(reason: "the screen is locked") }
        guard IsSecureEventInputEnabled() else { return [] }
        let owner = session["kCGSSessionSecureInputPID"] as? pid_t ?? 0
        if scene.hidden.contains(owner) || (owner == scene.app.processID && !scene.tree.secure.isEmpty) { return [] }
        guard owner != 0, let field = AXTree.element(AXUIElementCreateApplication(owner), "AXFocusedUIElement").flatMap(AXTree.live), field.isSecure, let frame = field.frame else {
            throw Withheld(reason: "a password is being typed somewhere")
        }
        return [frame]
    }

    /// Nothing may be captured while the person is away or the displays are being rearranged.
    private nonisolated func stopCaptureWhenTheScreenGoesAway() {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            _ = workspace.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in self?.release() }
        }
        _ = DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: nil) { [weak self] _ in self?.release() }
        _ = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: nil) { [weak self] _ in self?.release() }
    }
}
