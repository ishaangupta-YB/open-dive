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

    /// In a lock and not in the actor, so that a change counts at once, also for a look that is running.
    private nonisolated let rules: Mutex<ViewingRules>
    /// Windows that the last look at them found hidden, for whoever wants to act on one. A hidden snapshot does not say why.
    private nonisolated let hiddenWindows = Mutex<Set<WindowKey>>([])
    private struct WindowKey: Hashable { var process: Int32, window: UInt32 }
    let capture: ScreenCapture
    private var web = WebAccess()
    private var generation = 0
    private var accessUntil = Moment(nanoseconds: 0)
    /// Accessibility handles for the last few snapshots, so an ID can be turned back into an element.
    private var handles: [Int: [AXHandle]] = [:]
    private var focuses: [Int: AXHandle] = [:]
    private var last: Scene?
    private var apps: [pid_t: (bundleID: String, isSecret: Bool)] = [:]
    /// Password fields seen lately, for when one is no longer marked as such.
    private var secrets: [(field: AXTree.SecureField, window: UInt32, title: String)] = []
    /// Where the windows of private apps are, and since when.
    private var privatePlaces: [UInt32: Rect<ScreenSpace>] = [:], privateSince = Moment(nanoseconds: 0)
    /// A window that closes, hides, minimises or moves is drawn for a while where no list of windows has it any more. macOS leaves private
    /// ones out of the picture nearly always, but not always (board #97), and then only our cover is left, which needs the place.
    private static let privateRest: UInt64 = 600
    /// How often a picture had to wait for that, for the tests.
    private(set) var privateWaits = 0
    /// Text that the last picture proved invisible. Readings without a picture leave it out too, so that the
    /// same screen is described in the same way.
    private var unseen: Set<Text> = []
    private struct Text: Hashable { var handle: AXHandle, label: String, frame: Rect<ScreenSpace>? }

    /// Whether the screen is captured at full size, so that signs can be cut from that. What is sent is as large as ever.
    private let isSharp: Bool
    private var whole: (generation: Int, image: CGImage, viewport: Viewport)?

    /// This program. A test gives another one that part.
    private let own: pid_t
    /// How long a look waits for a picture that macOS has not given yet, in milliseconds. A blind request costs the model more time.
    private let patience: UInt64
    /// Looks in a row of this task for which macOS had no picture. One that is withheld for a reason does not count. After two of them nobody waits any more until a picture has come again, or a whole task would
    /// go by with waiting.
    private var inVain = 0
    /// Of the last fifty looks that wanted a picture: whether they got one. Private ones do not count. Only numbers, and only until we quit.
    private var record: [Bool] = []
    var lookRecord: (seen: Int, of: Int) { (record.count(where: \.self), record.count) }

    init(excluded: Set<String>, capture: ScreenCapture = ScreenCapture(), isSharp: Bool = false, own: pid_t = getpid(), patience: UInt64 = 3_000) {
        (self.own, self.patience) = (own, patience)
        self.isSharp = isSharp
        self.capture = capture
        rules = Mutex(ViewingRules(apps: excluded))
        // A hung app must not hang us. The default is six seconds.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.25)
        stopCaptureWhenTheScreenGoesAway()
    }

    /// What had the keyboard focus in that snapshot, also when it is something that is not listed, such as a chart in a sheet.
    func focus(of generation: Int) -> AXHandle? { focuses[generation] }

    /// The live element behind an ID, for acting on it.
    func handle(_ id: ElementID) throws(DriverError) -> AXHandle {
        guard let list = handles[id.generation], let h = list[safe: id.index] else { throw .staleElement(id) }
        return h
    }

    nonisolated func apply(_ preferences: Preferences) { rules.withLock { $0.take(preferences) } }
    nonisolated func exclude(windows: Set<UInt32>) { rules.withLock { $0.windows = windows } }

    /// Whether the person keeps this app, window or page to themselves. Whoever acts has to ask too: something may have been
    /// hidden after the look that the action is based on.
    nonisolated func isOffLimits(_ app: AppInfo) -> Bool {
        let rules = rules.withLock { $0 }
        return Exclusions.contains(app.bundleID) || rules.apps.contains(app.bundleID) || rules.windows.contains(app.windowID) || app.url.map(rules.hides(page:)) ?? false
            || rules.hidesPrivateBrowsing && Browser(app.bundleID)?.isPrivate(title: app.windowTitle) ?? false
            || hiddenWindows.withLock { $0.contains(WindowKey(process: app.processID, window: app.windowID)) }
    }

    /// Ends the capture without waiting for it. The next task begins with all its patience: its first look matters most.
    nonisolated func release() { Task { await capture.stop() }; Task { await forgetWaiting() } }
    private func forgetWaiting() { inVain = 0 }

    /// The app that gets the keyboard, and its window. `NSWorkspace` only notices a switch when the main run
    /// loop turns, so it is asked last.
    nonisolated static func front() -> (processID: pid_t, windowID: UInt32)? {
        guard let pid = frontProcess() else { return nil }
        let window = AXTree.element(AXUIElementCreateApplication(pid), "AXFocusedWindow")
        return (pid, window.map { WindowServer.number(of: $0, processID: pid, in: WindowServer.windows()) } ?? 0)
    }

    private nonisolated static func frontProcess() -> pid_t? {
        var pid: pid_t = 0
        // Our bar takes the keyboard without being the app in front. What the person works in is the app behind it.
        if let app = AXTree.element(AXUIElementCreateSystemWide(), "AXFocusedApplication"), AXUIElementGetPid(app, &pid) == .success, pid != getpid() { return pid }
        // When the last app quits, nothing has the keyboard, and the desktop is what a person sees.
        return NSWorkspace.shared.frontmostApplication.flatMap { $0.isTerminated ? nil : $0.processIdentifier }
            ?? NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier
    }

    /// Why the last look was not whole, how many elements it has and how long reading took. For tests.
    var lastReading: (gaps: [String], elements: Int, ms: Double, secrets: Int) {
        last.map { ($0.tree.gaps, $0.tree.elements.count, Double($0.end.nanoseconds - min($0.start.nanoseconds, $0.end.nanoseconds)) / 1e6, $0.tree.secure.count) } ?? ([], 0, 0, 0)
    }

    // MARK: Looking

    func signs(in snapshot: Snapshot) -> SignSheet? {
        defer { whole = nil } // large, and of no further use
        return SignSheet.draw(snapshot, from: whole.flatMap { $0.generation == snapshot.generation ? ($0.image, $0.viewport) : nil })
    }
    private var sent = ImageLimits.standard

    func observe(_ detail: ObservationDetail) async throws -> Snapshot {
        var scene = try await lookPatiently(forPicture: detail != .elements)
        var shot: Screenshot?
        if case .full(let limits) = detail, !scene.isPrivate {
            let givesUp = Moment.now + (inVain < 2 ? patience : 0)
            do {
                let taken = try await photographPatiently(scene, limits: limits, until: givesUp)
                scene = taken.scene
                unseen = taken.invisible
                shot = taken.screenshot
                if let shot, let window = scene.window, window.intersection(shot.viewport.screen) == nil {
                    scene.notes.append("The window in front is on another display than the one the user chose to work on. The screenshot shows the chosen one.")
                }
                if shot != nil { inVain = 0 }
            } catch let error as Withheld { scene.notes.append("There is no screenshot: \(error.reason).")
            } catch CaptureError.waiting {
                inVain += 1
                let isAsking = scene.windows.contains { $0.layer > 0 && NSRunningApplication(processIdentifier: $0.processID)?.bundleIdentifier == "com.apple.UserNotificationCenter" }
                scene.notes.append(isAsking ? "There is no screenshot: macOS is asking the user whether the screen may be recorded. Only they can answer." : "There is no screenshot yet: macOS is still starting the capture.")
            } catch is CaptureError {
                inVain += 1
                scene.notes.append("There is no screenshot: the screen could not be captured.")
            }
        }
        if case .full = detail, !scene.isPrivate {
            record = (record + [shot != nil]).suffix(50)
            if shot == nil { scene.notes.append("You are working without a picture. What only a picture shows, such as signs without a name, you cannot know now. You may look again.") }
        }
        if !unseen.isEmpty {
            let (visible, kept) = scene.tree.elements.leavingOut { $0.role == "StaticText" && unseen.contains(text($0, in: scene)) }
            if visible.count < scene.tree.elements.count { scene.tree.hasHidden = true }
            // A mark on something that is left out moves to its neighbour.
            scene.tree.moreAbove = Set(scene.tree.moreAbove.compactMap { edge in kept.firstIndex { $0 >= edge } })
            scene.tree.moreBelow = Set(scene.tree.moreBelow.compactMap { edge in kept.lastIndex { $0 <= edge } })
            scene.tree.handles = kept.map { scene.tree.handles[$0] }
            scene.tree.elements = visible
        }
        last = scene
        handles[scene.generation] = scene.tree.handles
        focuses[scene.generation] = scene.focus
        for old in handles.keys.sorted().dropLast(4) { (handles[old], focuses[old]) = (nil, nil) }
        if scene.tree.hasHidden { scene.notes.append("Elements that are scrolled out of view, covered or invisible are not listed.") }
        var snapshot = Snapshot(generation: scene.generation, app: scene.app, elements: scene.tree.elements, screenshot: shot,
                                isSecureInputActive: IsSecureEventInputEnabled(), isPartial: scene.isPartial, notes: scene.notes)
        snapshot.moreAbove = scene.tree.moreAbove
        snapshot.moreBelow = scene.tree.moreBelow
        return snapshot
    }

    private func text(_ e: UIElement, in scene: Scene) -> Text { Text(handle: scene.tree.handles[e.id.index], label: e.label, frame: e.frame) }

    /// Runs many times per action, so it trusts the last reading for where the password fields are, and only
    /// asks those fields again.
    func fingerprint() async throws -> Fingerprint? {
        guard let front = Self.front() else { return nil }
        let isKnown = last.map { ($0.app.processID, $0.app.windowID) == front && $0.end + 1_000 > .now } ?? false
        guard let scene = isKnown ? last : try look(at: Self.frontApp()), !scene.isPrivate, scene.tree.isComplete, let area = scene.window,
              let display = display(for: area) else { return nil }
        do {
            let input = try secureInput(in: scene)
            let shown = try await capture.frame(of: display.id, area: display.frame, limits: nil, hiding: scene.hidden.union(scene.notices), windows: scene.rules.windows, after: .now + Self.lag(scene))
            let fields = scene.tree.secure.map { AXTree.SecureField(handle: $0.handle, frame: AXTree.frame(of: $0.handle.ref), name: $0.name) }
            let windows = WindowServer.windows()
            guard privateProcesses(in: windows).isSubset(of: scene.hidden) else { return nil }
            let picture = try paint(shown, masks: input + Self.sweep(scene.tree.secure, fields), unread: [], windows: windows, in: scene)
            guard let visible = area.intersection(picture.viewport.screen) else { return nil }
            let columns = min(max(Int(visible.size.width / 24), 1), 80), rows = min(max(Int(visible.size.height / 24), 1), 80)
            return picture.brightness(of: visible, columns: columns, rows: rows).flatMap { Fingerprint(area: visible, columns: columns, rows: rows, cells: $0) }
        } catch is Withheld { return nil } catch is CaptureError { return nil }
    }

    /// One reading of the app in front, and of what lies around its window.
    private struct Scene {
        var generation: Int, app: AppInfo, tree = AXTree.Tree(), window: Rect<ScreenSpace>? = nil
        var focus: AXHandle?
        var windows: [ScreenWindow] = []
        /// Private apps with something on screen.
        var hidden: Set<pid_t> = []
        /// Whoever draws the notifications. Left out of pictures without a trace, because its window covers the whole screen.
        var notices: Set<pid_t> = []
        var rules = ViewingRules()
        var isPrivate = false, isPartial = false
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

    /// Between two apps nothing is in front for a moment, which is no reason to end a task. And whoever asks while a window of ours is in
    /// front means the app behind it: ours hides as soon as the task has begun, and the first look was often faster. It then told the
    /// model that the screen is private (0.3.0, whenever Home was open). If ours stays all the same, the look goes past it.
    private func lookPatiently(forPicture: Bool) async throws -> Scene {
        for _ in 0..<40 {
            // One answer for both the question and the look, because the next one can differ.
            if let app = Self.frontApp(), app.processIdentifier != own { return try look(at: app, forPicture: forPicture) }
            try await Task.sleep(for: .milliseconds(20))
        }
        let app = Self.frontApp()
        return try look(at: app?.processIdentifier == own ? Self.appBehind(own) : app, forPicture: forPicture)
    }

    /// Whose window lies next below all of ours. With none it is the desktop, and so Finder.
    private nonisolated static func appBehind(_ own: pid_t) -> NSRunningApplication? {
        for window in WindowServer.windows() where window.layer == 0 && window.processID != own {
            if let app = NSRunningApplication(processIdentifier: window.processID), app.activationPolicy == .regular, !app.isTerminated { return app }
        }
        return NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
    }

    private nonisolated static func frontApp() -> NSRunningApplication? { frontProcess().flatMap { NSRunningApplication(processIdentifier: $0) } }

    private func look(at app: NSRunningApplication?, forPicture: Bool = false) throws -> Scene {
        try checkAccess()
        guard let running = app else { throw DriverError.unsupported("no app in front") }
        let pid = running.processIdentifier
        generation += 1
        let bundleID = running.bundleIdentifier ?? "pid.\(pid)"
        var scene = Scene(generation: generation, app: AppInfo(bundleID: bundleID, name: running.localizedName ?? bundleID, processID: pid))
        scene.windows = WindowServer.windows()
        scene.hidden = privateProcesses(in: scene.windows)
        scene.notices = Set(scene.windows.map(\.processID)).filter { identity(of: $0)?.bundleID == "com.apple.notificationcenterui" }
        let rules = rules.withLock { $0 }
        scene.rules = rules
        notePrivate(scene.windows, hidden: scene.hidden, rules)
        apps = apps.filter { entry in scene.windows.contains { $0.processID == entry.key } }

        let app = AXUIElementCreateApplication(pid)
        let window = isPrivate(pid) ? nil : AXTree.element(app, "AXFocusedWindow") ?? AXTree.element(app, "AXMainWindow")
        if let window { scene.app.windowID = WindowServer.number(of: window, processID: pid, in: scene.windows) }
        /// Says nothing about the window but that it is there.
        func hidden(_ why: String) -> Scene {
            _ = hiddenWindows.withLock { $0.insert(WindowKey(process: pid, window: scene.app.windowID)) }
            var empty = Scene(generation: scene.generation, app: AppInfo(bundleID: bundleID, name: scene.app.name, processID: pid, windowID: scene.app.windowID))
            (empty.windows, empty.hidden, empty.notices, empty.rules, empty.isPrivate) = (scene.windows, scene.hidden, scene.notices, rules, true)
            empty.notes = [why]
            return empty
        }
        guard !isPrivate(pid), !rules.windows.contains(scene.app.windowID) else { return hidden("This app is private. It cannot be read or shown.") }
        let browser = Browser(bundleID), about = window.map { WindowFacts($0, needsPage: !rules.sites.isEmpty) } ?? WindowFacts()
        if let why = rules.whyHidden(browser, about) { return hidden(why) }
        scene.app.windowTitle = about.title ?? ""
        // While a file is renamed, Finder hangs the field on the app itself, outside every window.
        let focused = AXTree.element(app, "AXFocusedUIElement")
        let loose = focused.flatMap { e in
            guard let window, !CFEqual(e, window), let parent = AXTree.element(e, "AXParent"), CFEqual(parent, app) else { return nil }
            return e
        } as AXUIElement?
        // Without a window, whatever the app has: the desktop, for one.
        let roots = [window ?? app, loose, AXTree.element(app, "AXMenuBar")].compactMap { $0 }
        scene.focus = focused.map(AXHandle.init)
        scene.tree = try AXTree.read(roots, focused: focused, for: .elements(generation: generation, forPicture: forPicture),
                                     windows: scene.windows, displays: WindowServer.displays().map(\.frame),
                                     secrets: knownSecrets(in: scene.app.windowID, titled: scene.app.windowTitle))
        remember(scene.tree.secure, in: scene.app.windowID, titled: scene.app.windowTitle)
        scene.app.url = scene.tree.url
        scene.window = scene.windows.first { $0.id == scene.app.windowID }?.frame ?? window.flatMap(AXTree.frame)
        scene.end = scene.tree.readAt
        if !scene.tree.isComplete {
            scene.isPartial = true
            scene.notes.append(scene.tree.elements.isEmpty ? "The app is not answering." : "Only part of the window could be read.")
        }
        if web.isWaiting(for: running, hasWebContent: scene.tree.hasWebContent) {
            scene.isPartial = true
            scene.notes.append("The page's elements are not available yet. Use the screenshot, or wait and look again.")
        }
        if let why = rules.whyHidden(browser, about, tree: scene.tree) { return hidden(why) }
        _ = hiddenWindows.withLock { $0.remove(WindowKey(process: pid, window: scene.app.windowID)) }
        return scene
    }

    /// Only what is really kept from us. Ours do not count: they hold no secrets, and the pointer moves all the time. Nor does an app that has
    /// only just started and that nobody knows yet: it is hidden as well, but every start of an app would then cost 0.6 s.
    private func notePrivate(_ windows: [ScreenWindow], hidden: Set<pid_t>, _ rules: ViewingRules) {
        let places = Dictionary(windows.filter { $0.processID != getpid() && (rules.windows.contains($0.id) || hidden.contains($0.processID) && identity(of: $0.processID) != nil) }.map { ($0.id, $0.frame) }) { a, _ in a }
        if places != privatePlaces { (privatePlaces, privateSince) = (places, .now) }
    }

    /// Asking macOS takes longer than reading a small window, so the answer holds for a second.
    private func checkAccess() throws {
        guard accessUntil < .now else { return }
        guard Permissions.accessibility != .none else { throw DriverError.permissionLost("Accessibility") }
        accessUntil = .now + 1_000
    }

    private func knownSecrets(in window: UInt32, titled title: String?) -> AXTree.Secrets {
        let here = secrets.filter { $0.window == window && (title == nil || $0.title == title) }
        return AXTree.Secrets(handles: Set(secrets.map(\.field.handle)), places: here.map(\.field))
    }

    /// Kept while their app runs, the latest 200.
    private func remember(_ fields: [AXTree.SecureField], in window: UInt32, titled title: String) {
        for field in fields {
            secrets.removeAll { $0.field.handle == field.handle }
            secrets.append((field, window, title))
        }
        secrets = secrets.suffix(200).filter { secret in
            var pid: pid_t = 0
            return AXUIElementGetPid(secret.field.handle.ref, &pid) == .success && (kill(pid, 0) == 0 || errno != ESRCH)
        }
    }

    func privateProcesses(in windows: [ScreenWindow]) -> Set<pid_t> { Set(windows.filter { !$0.isWindowServers }.map(\.processID)).filter(isPrivate) }

    func isPrivate(_ pid: pid_t) -> Bool {
        if pid == getpid() { return true }
        // An app that has only just started may not be registered yet. Nobody knows what it is, so it stays
        // hidden, and the answer is not kept.
        guard let app = identity(of: pid) else { return true }
        return app.isSecret || rules.withLock { $0.apps.contains(app.bundleID) }
    }

    private func identity(of pid: pid_t) -> (bundleID: String, isSecret: Bool)? {
        if let known = apps[pid] { return known }
        guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        let id = app.bundleIdentifier ?? "", answer = (bundleID: id, isSecret: Exclusions.contains(id))
        apps[pid] = answer
        return answer
    }

    /// The one the person chose to work on, or the one that shows the window.
    private func display(for window: Rect<ScreenSpace>?) -> (id: CGDirectDisplayID, frame: Rect<ScreenSpace>)? {
        let wanted = rules.withLock { $0.display }
        return wanted.flatMap { name in WindowServer.displays().first { DisplayNames.shared[$0.id] == name } } ?? WindowServer.display(showing: window)
    }

    // MARK: Pictures

    /// Why a picture must not leave this process.
    private struct Withheld: Error { var reason: String }

    private struct Photograph { var scene: Scene, screenshot: Screenshot?, invisible: Set<Text> }

    /// Tries again while the only thing missing is the picture itself. What is withheld for a reason stays withheld. Every new try looks at
    /// the elements again, so that both show the same moment.
    private func photographPatiently(_ first: Scene, limits: ImageLimits, until end: Moment) async throws -> Photograph {
        var scene = first
        while true {
            do { return try await photograph(scene, limits: limits) } catch let error as CaptureError {
                // While macOS asks the person, only they can help, and waiting only delays the model's answer.
                let isAsking = scene.windows.contains { $0.layer > 0 && NSRunningApplication(processIdentifier: $0.processID)?.bundleIdentifier == "com.apple.UserNotificationCenter" }
                guard !isAsking, Moment.now < end else { throw error }
            }
            try await Task.sleep(for: .milliseconds(100))
            scene = try await lookPatiently(forPicture: true)
            if scene.isPrivate { return Photograph(scene: scene, screenshot: nil, invisible: []) }
        }
    }

    /// Takes a picture that shows the same moment as the elements, with every secret painted over.
    ///
    /// When the window was redrawn in between, a picture taken between two equal readings also counts. With a
    /// password field nothing may move at all, because an animation shows the field where accessibility
    /// says it no longer is. A window that never rests is shown in the end, and the model is told.
    private func photograph(_ first: Scene, limits: ImageLimits) async throws -> Photograph {
        guard let display = display(for: first.window) else { throw CaptureError.noFrame }
        var scene = first, restless = 0
        (sent, whole) = (limits, nil)
        for _ in 0..<40 {
            // Something private has just gone or moved. The picture waits until nothing of that can be on the screen any more.
            while privateSince + Self.privateRest > .now {
                restless += 1
                privateWaits += 1
                guard restless <= 3 else { throw Withheld(reason: "a private window keeps moving") }
                let end = privateSince + Self.privateRest
                while end > .now { try await Task.sleep(for: .milliseconds(10)) }
                scene = try await lookPatiently(forPicture: true)
                if scene.isPrivate { return Photograph(scene: scene, screenshot: nil, invisible: []) }
            }
            let since = privateSince
            guard scene.tree.isComplete else { throw Withheld(reason: "the window could not be checked for password fields") }
            let current = scene
            func frame(after: Moment) async throws -> Frame {
                try await capture.frame(of: display.id, area: display.frame, limits: isSharp ? ImageLimits(maxLongEdge: 5_120, maxPixels: 15_000_000) : limits, hiding: current.hidden.union(current.notices), windows: current.rules.windows, after: after + Self.lag(current))
            }
            let known = Dictionary(uniqueKeysWithValues: scene.windows.map { ($0.id, knownSecrets(in: $0.id, titled: nil)) })
            let browsers = Dictionary(scene.windows.compactMap { w in identity(of: w.processID).flatMap { Browser($0.bundleID) }.map { (w.processID, $0) } }) { a, _ in a }
            async let others = passwordsBehind(current, on: display.frame, secrets: known, browsers: browsers)
            let shown = try await frame(after: scene.tree.secure.isEmpty ? scene.start : scene.end), behind = await others
            let input = try secureInput(in: scene)
            let masks = try Self.located(scene.tree.secure.map(\.frame) + behind.fields.map(\.field.frame)) + input
            let now = WindowServer.windows()
            notePrivate(now, hidden: privateProcesses(in: now), scene.rules)
            // Developed now, because the check below has to wait for the screen anyway.
            let photograph = try develop(scene, paint(shown, masks: masks, unread: behind.unread, windows: now, in: scene))

            // The elements were read while and after this was drawn. If nothing was redrawn until now, they belong together.
            let watched = [scene.window].compactMap { $0 } + behind.fields.map(\.window.frame)
            let later = try await frame(after: scene.end)
            let changed = later.changes(since: scene.start).filter { area in
                watched.contains { $0.intersection(area) != nil } && !masks.contains { $0.contains(area) }
            }
            // The blinking cursor of a password field can reach a little beyond it, and is not a movement. But a field
            // that moved a little looks the same, so then all of that surrounding is covered.
            let wider = masks.map { $0.union($0, margin: 8) }, changes = changed.filter { area in !wider.contains { $0.contains(area) } }
            // Something private may have come up after the capture began.
            func covers(_ windows: [ScreenWindow]) -> Bool { privateProcesses(in: windows).isSubset(of: current.hidden) }
            if changes.isEmpty, covers(now), privateSince == since {
                return changed.isEmpty ? photograph : try develop(scene, paint(shown, masks: masks, unread: behind.unread, windows: now, in: scene), thenCover: wider)
            }

            var next = try await lookPatiently(forPicture: true)
            if next.isPrivate { return Photograph(scene: next, screenshot: nil, invisible: []) }
            let hasSecrets = !masks.isEmpty || !next.tree.secure.isEmpty, isSame = next.matches(scene)
            let isLate = Moment.now > first.start + (hasSecrets ? 600 : 300)
            if covers(next.windows), privateSince == since, next.tree.isComplete, next.app.isSameWindow(as: scene.app), isLate || isSame && !hasSecrets {
                if !isSame { next.notes.append("The window keeps changing. Its elements and the screenshot may not show the same moment.") }
                let fields = try masks + Self.sweep(scene.tree.secure, next.tree.secure)
                // Only `later` lies between the two readings.
                return try develop(next, paint(later, masks: fields, unread: behind.unread, windows: next.windows, in: scene), thenCover: Self.cover(fields, redrawn: changed))
            }
            scene = next
        }
        throw Withheld(reason: "the screen keeps changing")
    }

    /// `thenCover` goes on last: the edge of a cover makes empty places around it look like something, and hidden text
    /// there would be listed.
    private func develop(_ scene: Scene, _ picture: Picture, thenCover: [Rect<ScreenSpace>] = []) -> Photograph {
        let blank = scene.tree.elements.filter { $0.role == "StaticText" && !$0.isFocused && $0.frame.map(picture.isFlat) ?? false }
        for area in thenCover { picture.cover(area) }
        if isSharp { whole = picture.whole().map { (scene.generation, $0, picture.viewport) } }
        return Photograph(scene: scene, screenshot: picture.screenshot(within: isSharp ? sent : nil), invisible: Set(blank.map { text($0, in: scene) }))
    }

    /// How much later than accessibility the picture can show the same change, in milliseconds: up to one
    /// refresh for an ordinary app. Browsers draw pages in another process and took up to 32 when scrolling.
    private static func lag(_ scene: Scene) -> UInt64 { scene.tree.hasWebContent ? 40 : 17 }

    private func paint(_ frame: Frame, masks: [Rect<ScreenSpace>], unread: Set<UInt32>, windows: [ScreenWindow], in scene: Scene) throws -> Picture {
        guard let picture = Picture(frame) else { throw CaptureError.noFrame }
        for area in masks { picture.cover(area) }
        // Which of them is private is not said, and nobody needs one of them to find a window.
        for tile in DockTiles.minimised() { picture.cover(tile, gray: 0.5) }
        // What is private is covered, in case it got into the picture. Our overlay cannot: macOS leaves it out of all of them. It lies over
        // the whole screen, and until 0.2.0 that was all grey for the model as soon as our pointer was there.
        for (i, window) in windows.enumerated() where (window.isInPictures || window.processID != getpid()) && (unread.contains(window.id) || scene.hidden.contains(window.processID) || scene.rules.windows.contains(window.id)) {
            picture.cover(window.frame, behind: windows[..<i].filter { $0.hidesWhatIsBehind && !scene.hidden.contains($0.processID) && !scene.notices.contains($0.processID) }.map(\.frame), gray: 0.5)
        }
        return picture
    }

    private static func located(_ frames: [Rect<ScreenSpace>?]) throws -> [Rect<ScreenSpace>] {
        try frames.map { frame in
            guard let frame else { throw Withheld(reason: "a password field could not be located") }
            return frame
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

    /// What to cover when something was redrawn around password fields. A field that swung out and back is at the same
    /// place in both readings, and was not in between. But whatever moves is redrawn, so it can only have been there.
    static func cover(_ fields: [Rect<ScreenSpace>], redrawn: [Rect<ScreenSpace>]) -> [Rect<ScreenSpace>] {
        let near = fields.map { $0.union($0, margin: 8) }
        let touching = redrawn.filter { area in near.contains { $0.intersection(area) != nil } }
        return fields + (touching.isEmpty ? [] : near + touching.map { $0.union($0, margin: 2) })
    }

    private struct Behind: Sendable { var fields: [(field: AXTree.SecureField, window: ScreenWindow)] = [], unread: Set<UInt32> = [] }

    /// Password fields in the other visible windows. A window that cannot be checked in time, or that the person wants
    /// hidden, is not shown.
    private nonisolated func passwordsBehind(_ scene: Scene, on display: Rect<ScreenSpace>, secrets: [UInt32: AXTree.Secrets], browsers: [pid_t: Browser]) async -> Behind {
        let displays = WindowServer.displays().map(\.frame)
        let others = scene.windows.enumerated().filter { i, w in
            (0...8).contains(w.layer) && w.id != scene.app.windowID && !scene.hidden.contains(w.processID) && w.frame.intersection(display).map { seen in
                !scene.windows[..<i].contains { $0.hidesWhatIsBehind && $0.frame.contains(seen) }
            } ?? false
        }.map(\.element)
        guard !others.isEmpty else { return Behind() }
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInteractive).async {
                let found = Mutex(Behind()), rules = scene.rules
                /// Apps with a hidden window, and windows that are in no list, such as what drops down from an address field.
                let ruled = Mutex<(apps: Set<pid_t>, loose: [ScreenWindow])>(([], []))
                DispatchQueue.concurrentPerform(iterations: others.count) { i in
                    let window = others[i]
                    var list: CFTypeRef?
                    let error = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(window.processID), "AXWindows" as CFString, &list)
                    let all = (list as? [AXUIElement] ?? []).map { ($0, WindowServer.number(of: $0, processID: window.processID, in: scene.windows)) }
                    // An app that does not answer, or may not be asked, could have a password field on show.
                    guard error == .success, let match = all.first(where: { $0.1 == window.id })?.0 else {
                        // A window that is missing from a full list has no field accessibility could tell us about.
                        if error != .success || all.contains(where: { $0.1 == 0 }) { found.withLock { _ = $0.unread.insert(window.id) } } else { ruled.withLock { $0.loose.append(window) } }
                        return
                    }
                    func hide() {
                        found.withLock { _ = $0.unread.insert(window.id) }
                        ruled.withLock { _ = $0.apps.insert(window.processID) }
                    }
                    let browser = browsers[window.processID], about = browser != nil || !rules.sites.isEmpty ? WindowFacts(match, needsPage: !rules.sites.isEmpty) : WindowFacts()
                    if rules.whyHidden(browser, about) != nil { return hide() }
                    let tree = try? AXTree.read([match], for: .passwords, windows: scene.windows, displays: displays, secrets: secrets[window.id] ?? .init(), budget: 100)
                    if let tree, rules.whyHidden(browser, about, tree: tree) != nil { return hide() }
                    found.withLock { f in
                        if let tree, tree.isComplete { f.fields += tree.secure.map { ($0, window) } } else { f.unread.insert(window.id) }
                    }
                }
                let loose = ruled.withLock { r in r.loose.filter { r.apps.contains($0.processID) }.map(\.id) }
                found.withLock { $0.unread.formUnion(loose) }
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
