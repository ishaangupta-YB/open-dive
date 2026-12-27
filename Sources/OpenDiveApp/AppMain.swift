import AppKit
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import OpenDiveSession
import OpenDiveVoice

/// Puts the app together: one driver, one watcher and one session for the life of the process.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine: LiveSession
    private let desktop = MacDesktop()
    private let app: AppContext
    private var menuBar: MenuBar?
    private var isQuitting = false

    override init() {
        let preferences = PreferenceStore(), keys = KeyStore(environment: ProcessInfo.processInfo.environment, vault: KeyGuard(Keychain()))
        let folder = URL.applicationSupportDirectory.appending(path: Brand.bundleID)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let gateway = Provider.named(Gateway.provider)!
        let voice = MacVoice(name: gateway.name, voice: { await preferences.value.speakingVoice }) { CloudChoice(await preferences.value, key: (try? keys.key(for: gateway)) ?? nil) }
        engine = LiveSession(SessionParts(driver: desktop, watcher: MacWatcher(), keys: keys, preferences: { await preferences.value }, folder: folder, voice: voice.parts))
        app = AppContext(session: Session(engine), preferences: preferences, keys: keys, desktop: desktop, history: engine, voice: voice)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainMenu.install(app)
        menuBar = MenuBar(app)
        Task { [app] in
            let gateway = Provider.named(Gateway.provider), p = app.preferences.value, spec = ModelSpec(p.model)
            await KeyQuestion.settle(app.keys, [Provider.named(spec.provider), p.cloudVoice == nil ? nil : gateway].compactMap { $0 })
            start()
        }
    }

    private func start() {
        app.launch()
        // Whoever starts an app wants to see that it runs. Setup is there by itself while something is missing.
        if !hasWindow { app.show(.settings(.home)) }
        follow({ [app] in app.session.state.hasTask }) { if $0 { Self.stepBack() } }
    }

    /// The bar, the card and the questions are no windows of this kind: they come and go by themselves.
    private var hasWindow: Bool { NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) } }

    /// Our own window would lie over what the agent works on, and nobody can click through it. Our icon brings it back.
    private static func stepBack() { NSApp.hide(nil) }

    /// The icon in the Dock was clicked, or the app was opened again in Finder.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasWindow, !app.parts.isEmpty { app.show(.settings(.home)) }
        return true
    }

    /// ⌘Tab brings an app forward without a word to it. When another app quits, macOS brings us forward too, and then nothing opens.
    func applicationDidBecomeActive(_ notification: Notification) {
        guard !app.parts.isEmpty, !hasWindow, CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .flagsChanged) < 0.5 else { return }
        app.show(.settings(.home))
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        menuBar?.fill(menu)
        return menu
    }

    /// Stops the agent first, so that nothing is held down when we are gone. An engine that does not answer cannot
    /// keep the app open.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isQuitting else { return .terminateLater }
        isQuitting = true
        Task { [engine, desktop] in
            await atMost(.seconds(2)) {
                await engine.send(.stop)
                await desktop.releaseAll()
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

/// Returns when `work` is done or the time is up, whichever comes first. Then nobody waits for the rest of it.
func atMost(_ limit: Duration, _ work: @escaping @Sendable () async -> Void) async {
    let (done, finish) = AsyncStream.makeStream(of: Void.self)
    Task { await work(); finish.finish() }
    Task { try? await Task.sleep(for: limit); finish.finish() }
    for await _ in done {}
}

/// Where the app starts. The launcher calls it and does nothing else.
public enum AppMain {
    @MainActor private static var delegate: AppDelegate?

    @MainActor public static func run() {
        let app = NSApplication.shared
        guard Installation.mayRun() else { return }
        let delegate = AppDelegate()
        Self.delegate = delegate // AppKit does not keep it
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
    }
}
