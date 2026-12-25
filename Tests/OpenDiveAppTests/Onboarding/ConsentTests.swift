import AppKit
import Foundation
import Network
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import OpenDiveSession
import OSLog
import Synchronization
import Testing
@testable import OpenDiveApp

/// S-29 with the real thing: the app's own parts, its real session and the real desktop. What macOS writes about screen
/// capture and a server on this Mac are the witnesses, so nothing of ours can hide a look or a request from them.
extension Live { @Suite struct ConsentTests {
    /// Takes every connection to the address of a local model and never answers.
    private final class Listener: Sendable {
        let count = Mutex(0)
        private let listener: NWListener
        init(port: UInt16) async throws {
            let listener = try NWListener(using: .tcp, on: NWEndpoint.Port(rawValue: port)!), ready = AsyncStream<Bool>.makeStream()
            self.listener = listener
            listener.stateUpdateHandler = { switch $0 { case .ready: ready.continuation.yield(true); case .failed: ready.continuation.yield(false); default: break } }
            listener.newConnectionHandler = { [weak self] connection in
                self?.count.withLock { $0 += 1 }
                connection.start(queue: .global())
            }
            listener.start(queue: .global())
            guard await ready.stream.first(where: { _ in true }) == true else { throw StageFailure(description: "port \(port) is taken") }
        }
        deinit { listener.cancel() }
    }

    private struct CountingDriver: DesktopDriver {
        let desktop: MacDesktop, looks: Mutex<Int>.Box
        func observe(_ detail: ObservationDetail) async throws -> Snapshot { looks.add(); return try await desktop.observe(detail) }
        func fingerprint() async throws -> Fingerprint? { looks.add(); return try await desktop.fingerprint() }
        func perform(_ action: Action, in snapshot: Snapshot) async throws { looks.add() }
        func releaseAll() async { await desktop.releaseAll() }
        func apply(_ preferences: Preferences) async { await desktop.apply(preferences) }
    }

    /// What ScreenCaptureKit has written in this process since then.
    private func captures(since date: Date) throws -> [String] {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        return try store.getEntries(at: store.position(date: date), matching: NSPredicate(format: "subsystem == 'com.apple.ScreenCaptureKit'")).compactMap { ($0 as? OSLogEntryLog)?.composedMessage }
    }

    @Test @MainActor func nothingIsCapturedOrSentBeforeTheYes() async throws {
        _ = NSApplication.shared
        // Whichever local server does not really run on this Mac.
        var found: (Listener, String)?
        for (port, provider) in [(1234, "lmstudio"), (9931, "llamacpp"), (11_434, "ollama")] as [(UInt16, String)] where found == nil { found = (try? await Listener(port: port)).map { ($0, provider) } }
        let (server, provider) = try #require(found, "a server runs on every one of these ports"), looks = Mutex<Int>.Box(), desktop = MacDesktop()
        let store = PreferenceStore(UserDefaults(suiteName: "consent-\(UUID().uuidString)")!), keys = KeyStore(vault: MemoryVault())
        store.value.model = "\(provider):a-model"
        store.value.strongerModel = nil
        let folder = FileManager.default.temporaryDirectory.appending(path: "consent-\(UUID().uuidString)")
        let engine = LiveSession(SessionParts(driver: CountingDriver(desktop: desktop, looks: looks), watcher: MacWatcher(), keys: keys, preferences: { await store.value }, folder: folder))
        let app = AppContext(session: Session(engine), preferences: store, keys: keys, desktop: desktop, history: engine)
        try await Task.sleep(for: .milliseconds(300)) // what an earlier test started
        let start = Date()

        app.launch()
        let setup = try #require(app.parts.lazy.compactMap { $0 as? OnboardingPart }.first), settings = try #require(app.parts.lazy.compactMap { $0 as? SettingsPart }.first)
        defer { for part in [setup.window, settings.window] { part?.orderOut(nil) } }
        #expect(setup.window?.isVisible == true && setup.model.step == .consent, "the first run did not open setup")
        for page in SettingsPage.allCases {
            app.show(.settings(page))
            try await Task.sleep(for: .milliseconds(150))
        }
        app.show(.setup)
        app.show(.bar)
        // Everything that could look or send, without the yes.
        #expect(setup.model.desk === settings.model.desk)
        setup.model.desk.test()
        setup.model.takePicture()
        setup.model.start("Open Calculator")
        app.session.send(.submit("Open Calculator"))
        app.session.send(.showMe("Where is the clock?"))
        try await Task.sleep(for: .seconds(2))
        let before = try captures(since: start)
        #expect(before.isEmpty && looks.value == 0 && server.count.withLock { $0 } == 0, "\(looks.value) looks, \(server.count.withLock { $0 }) requests, \(before.prefix(5))")
        #expect(setup.model.picture == .none && setup.model.trial == .none)

        // Both witnesses see it when it happens. Otherwise their silence means nothing.
        app.session.send(.stop)
        setup.model.agree()
        for _ in 0..<100 where server.count.withLock({ $0 }) == 0 { try await Task.sleep(for: .milliseconds(20)) }
        #expect(server.count.withLock { $0 } > 0, "the test of the model never arrived")
        setup.model.desk.stop()
        setup.model.takePicture()
        for _ in 0..<500 where setup.model.picture == .waiting { try await Task.sleep(for: .milliseconds(20)) }
        let after = try captures(since: start)
        let all = try OSLogStore(scope: .currentProcessIdentifier).getEntries(at: OSLogStore(scope: .currentProcessIdentifier).position(date: start)).compactMap { ($0 as? OSLogEntryLog).map { "\($0.subsystem)|\($0.sender)" } }
        print("METRIC logs \(Dictionary(all.map { ($0, 1) }, uniquingKeysWith: +))")
        print("METRIC picture \(setup.model.picture) \(setup.model.isDone(.picture)) \(setup.model.screen)")
        print("METRIC consent before: 0 captures, \(looks.value) looks; after: \(after.count) lines about captures, \(server.count.withLock { $0 }) requests")
        #expect(!after.isEmpty && setup.model.isDone(.picture))
    }
} }

extension Mutex where Value == Int {
    /// A count that can be shared.
    final class Box: Sendable {
        private let count = Mutex<Int>(0)
        var value: Int { count.withLock { $0 } }
        func add() { count.withLock { $0 += 1 } }
    }
}
