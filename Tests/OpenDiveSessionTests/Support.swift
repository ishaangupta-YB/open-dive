import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import OpenDiveVoice
import Synchronization
import Testing
@testable import OpenDiveSession

/// A person who can be seen, or not, and whose hand can be moved by a test.
final class FakeWatcher: PersonWatcher {
    struct State { var works = true, sees = true, mayResume = false; var onSignal: (@Sendable (TakeoverDetector.Signal) -> Void)?; var begun = 0 }
    let state = Mutex(State())
    func start(onSignal: @escaping @Sendable (TakeoverDetector.Signal) -> Void) -> Bool { state.withLock { $0.onSignal = $0.works ? onSignal : nil; return $0.works } }
    func stop() { state.withLock { $0.onSignal = nil } }
    func begin() { state.withLock { $0.begun += 1 } }
    func mayResume(after tier: RiskTier, sameApp: Bool) -> Bool { state.withLock { $0.mayResume } && sameApp && tier < .confirm }
    var isWatching: Bool { state.withLock { $0.sees && $0.onSignal != nil } }
    func signal(_ signal: TakeoverDetector.Signal) { state.withLock { $0.onSignal }?(signal) }
}

/// What a test and the session's closures both hold.
final class Shelf: Sendable {
    let choices = Mutex(Preferences())
    /// How long it takes to read them.
    let reading = Mutex(Duration.zero)
    /// By `provider:model`. One that is missing has no key.
    let models = Mutex<[String: any ModelClient]>([:])
    let asked = Mutex<[String]>([])
    let states = Mutex<[SessionState]>([])
}

/// Everything a session needs, held in memory, with a folder of its own.
final class Bench: Sendable {
    let desk: FakeDesktop
    let watcher = FakeWatcher()
    let shelf = Shelf()
    let folder: URL, ownsFolder: Bool
    let session: LiveSession

    static let quick = SessionTiming(handLeaves: .zero, question: .seconds(30), quietCheck: .milliseconds(5), markCheck: .milliseconds(5),
                                     voice: voiceTiming, settle: .milliseconds(20), settlePoll: .milliseconds(2), rest: .milliseconds(10))
    static var voiceTiming: Turn.Timing {
        var t = Turn.Timing()
        (t.pause, t.unfinished, t.settled, t.noisy, t.final, t.echo) = (.milliseconds(100), .milliseconds(200), .milliseconds(60), .milliseconds(400), .milliseconds(200), .milliseconds(100))
        return t
    }

    init(_ turns: [ScriptedModel.Turn] = [], items: [FakeDesktop.Item] = [], driver: (any DesktopDriver)? = nil, folder: URL? = nil, timing: SessionTiming = quick, voice: VoiceParts? = nil,
         _ change: (inout Preferences) -> Void = { _ in }, onChange: (@Sendable (SessionState) -> Void)? = nil) {
        desk = FakeDesktop(items: items)
        ownsFolder = folder == nil
        self.folder = folder ?? FileManager.default.temporaryDirectory.appending(path: "session-\(UUID().uuidString)")
        var preferences = Preferences()
        preferences.consent = .init(provider: "openrouter")
        change(&preferences)
        shelf.choices.withLock { [preferences] in $0 = preferences }
        let parts = SessionParts(driver: driver ?? desk, watcher: watcher, keys: KeyStore(), preferences: { [shelf] in
            if case let time = shelf.reading.withLock({ $0 }), time > .zero { try? await Task.sleep(for: time) }
            return shelf.choices.withLock { $0 }
        }, model: { [shelf] spec, _, _ in
            shelf.asked.withLock { $0.append(spec) }
            guard let model = shelf.models.withLock({ $0[spec] }) else { throw ModelError.missingKey(provider: "OpenRouter", variable: "OPENROUTER_API_KEY") }
            return model
        }, ownBundleID: "dev.own", folder: self.folder, voice: voice)
        session = LiveSession(parts, timing: timing) { [shelf] state in
            shelf.states.withLock { $0.append(state) }
            onChange?(state)
        }
        shelf.models.withLock { [preferences] in $0[preferences.model] = ScriptedModel(turns) }
    }

    deinit { if ownsFolder { try? FileManager.default.removeItem(at: folder) } }

    func model(_ turns: [ScriptedModel.Turn], for spec: String? = nil) -> ScriptedModel {
        let model = ScriptedModel(turns), spec = spec ?? shelf.choices.withLock { $0.model }
        shelf.models.withLock { $0[spec] = model }
        return model
    }

    var last: SessionState { shelf.states.withLock { $0.last ?? SessionState() } }

    /// The first state from now on, or already, for which it holds.
    @discardableResult
    func until(_ what: Comment? = nil, within: Duration = .seconds(10), at place: SourceLocation = #_sourceLocation, _ holds: (SessionState) -> Bool) async -> SessionState {
        let end = ContinuousClock.now + within
        while !holds(last) {
            guard ContinuousClock.now < end else { Issue.record(what ?? "never happened; last: \(self.last)", sourceLocation: place); return last }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return last
    }

    /// Submits and waits for the end.
    func run(_ text: String, at place: SourceLocation = #_sourceLocation) async -> SessionState {
        await session.send(.submit(text))
        return await until(at: place) { !$0.hasTask }
    }
}

func hang() async throws -> [ModelEvent] { try await Task.sleep(for: .seconds(3600)); return [] }
func finish(_ text: String) -> ScriptedModel.Turn { { _ in [.finished(summary: text)] } }

extension [HistoryItem] {
    var notes: [String] { compactMap { if case .note(let s) = $0 { s } else { nil } } }
    var userWords: [String] { compactMap { if case .user(let s) = $0 { s } else { nil } } }
}
