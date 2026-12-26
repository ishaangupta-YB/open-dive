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
        let preferences = PreferenceStore(), keys = KeyStore(environment: ProcessInfo.processInfo.environment, vault: Keychain())
        let folder = URL.applicationSupportDirectory.appending(path: Brand.bundleID)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let gateway = Provider.named(Gateway.provider)!
        let voice = MacVoice(name: gateway.name) { CloudChoice(await preferences.value, key: (try? keys.key(for: gateway)) ?? nil) }
        engine = LiveSession(SessionParts(driver: desktop, watcher: MacWatcher(), keys: keys, preferences: { await preferences.value }, folder: folder, voice: voice.parts))
        app = AppContext(session: Session(engine), preferences: preferences, keys: keys, desktop: desktop, history: engine, voice: voice)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainMenu.install()
        menuBar = MenuBar(app)
        app.launch()
    }

    /// Opened again from Finder or Launchpad while it runs.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        app.show(.bar)
        return false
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
        let app = NSApplication.shared, delegate = AppDelegate()
        Self.delegate = delegate // AppKit does not keep it
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
