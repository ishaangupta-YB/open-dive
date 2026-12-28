import AppKit
import Observation
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels

/// What setup needs from macOS, so that tests can play any Mac.
struct SystemAccess {
    var version = MacPrivacy.Version.current
    var control: @MainActor () -> ControlAccess = { Permissions.accessibility }
    var screen: @MainActor () -> Bool = { Permissions.screenRecording }
    var ask: @MainActor (Permissions.Pane, _ again: Bool) -> Void = { Permissions.ask(for: $0, again: $1) }
    var open: @MainActor (Permissions.Pane) -> Void = { Permissions.open($0) }
    var takeFirstPicture: @Sendable () async throws -> Void = { try await Permissions.takeFirstPicture() }
    var changes: @Sendable () -> AsyncStream<Void> = { Permissions.changes() }
    var controlChanges: @Sendable () -> AsyncStream<Void> = { Permissions.controlChanges() }
    var relaunch: @MainActor () -> Void = { Permissions.relaunch() }
}

/// In the order in which they are asked. Nothing looks at the screen or sends anything before the first one is done.
enum SetupStep: Int, CaseIterable, Identifiable, Comparable {
    case consent, model, control, screen, picture, task
    var id: Int { rawValue }
    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// Where setup stands. Nearly all of it is read from the Mac each time and not remembered, so it resumes by itself after a
/// relaunch, and a permission that was taken away brings its step back.
@MainActor @Observable final class SetupModel {
    /// The two things that cannot be read from anywhere.
    private struct Record: Codable { var hasPicture = false, isFinished = false }
    /// How the one picture stands.
    enum Picture: Hashable { case none, waiting, refused(String) }
    /// How the first task stands.
    enum Trial: Hashable { case none, running(String), ended(TaskResult), failed(String) }

    @ObservationIgnored let app: AppContext
    @ObservationIgnored let access: SystemAccess
    let desk: ModelDesk
    private(set) var control: ControlAccess
    private(set) var screen: Bool
    private(set) var picture = Picture.none
    private(set) var trial = Trial.none
    /// The question of macOS was put up for this pane, so what to do in System Settings is now the thing to say.
    private(set) var asked: Set<Permissions.Pane> = []
    var step: SetupStep
    private var record: Record { didSet { if let data = try? JSONEncoder().encode(record) { app.preferences.defaults.set(data, forKey: Self.store) } } }
    @ObservationIgnored private var photograph: Task<Void, Never>?
    private static let store = "setup"

    init(_ app: AppContext, access: SystemAccess = SystemAccess(), desk: ModelDesk? = nil) {
        self.app = app
        self.access = access
        self.desk = desk ?? ModelDesk(preferences: app.preferences, keys: app.keys)
        record = app.preferences.defaults.data(forKey: Self.store).flatMap { try? JSONDecoder().decode(Record.self, from: $0) } ?? Record()
        control = access.control()
        screen = access.screen()
        step = .consent
        step = missing.first ?? .task
    }

    var isFinished: Bool { record.isFinished }

    func isDone(_ step: SetupStep) -> Bool {
        switch step {
        case .consent: desk.hasConsent
        // Later on, choosing a model that was not tested is no reason to start setup again.
        case .model: desk.hasKey && (desk.isReady || record.isFinished)
        case .control: control != .none
        case .screen: screen
        // Without the permission the question has not been answered either.
        case .picture: record.hasPicture && screen
        case .task: record.isFinished
        }
    }

    var missing: [SetupStep] { SetupStep.allCases.filter { !isDone($0) } }
    /// Steps before the first missing one can be looked at again. Later ones have to wait.
    func isReachable(_ step: SetupStep) -> Bool { step <= missing.first ?? .task }
    /// Without these no task can run, whatever was finished before.
    var needsPerson: Bool { missing.contains { $0 < .task } }

    // MARK: What the person does

    func agree() {
        desk.agree()
        advance()
        // A key from the environment, or a local server, can be tried at once.
        if step == .model, desk.hasKey { desk.test() }
    }

    func ask(for pane: Permissions.Pane) {
        access.ask(pane, asked.contains(pane))
        asked.insert(pane)
    }

    /// Shows the box of macOS, if it has one, and ends when it was answered.
    func takePicture() {
        guard desk.hasConsent, screen, picture != .waiting else { return }
        picture = .waiting
        photograph = Task { [take = access.takeFirstPicture] in
            do {
                try await take()
                picture = .none
                record.hasPicture = true
                advance()
            } catch is CancellationError { picture = .none } catch {
                picture = .refused("macOS did not allow the picture. Try again, and choose Allow in its box.")
            }
        }
    }

    func start(_ task: String) {
        let task = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.isEmpty, !needsPerson else { return }
        trial = .running(task)
        isFresh = Self.isBlank(app.session.state)
        if !isFresh { app.session.send(.dismiss) }
        app.session.send(.submit(task))
    }

    /// Without a first task too: nobody has to do one.
    func finish() { record.isFinished = true }

    // MARK: What happens meanwhile

    /// Looks at the permissions again and goes on when the step on show is done.
    func refresh() {
        let new = access.control(), sees = access.screen()
        if new != control { control = new }
        if sees != screen { screen = sees }
        if new != .none { asked.remove(.control) }
        if sees { asked.remove(.screen) }
        advance()
    }

    /// Goes on from a finished step, and back when an earlier one is missing again.
    func advance() {
        guard let first = missing.first else { return }
        if isDone(step) || first < step { step = first }
    }

    /// Signing in again can be the last missing step on an already configured Mac.
    func continueSetup(close: () -> Void) {
        if missing.isEmpty { close() } else { advance() }
    }

    /// The first task is over when the session says how it ended. An older ending may still be on show when it starts.
    func follow(_ state: SessionState) {
        guard case .running = trial else { return }
        isFresh = isFresh || Self.isBlank(state)
        guard isFresh else { return }
        if case .failed(let why) = state.phase { trial = .failed(why) } else if let ending = state.ending, !state.hasTask {
            trial = .ended(ending)
            if case .completed = ending { record.isFinished = true }
        }
    }
    @ObservationIgnored private var isFresh = false
    private static func isBlank(_ state: SessionState) -> Bool { if case .failed = state.phase { false } else { state.ending == nil } }

    func stop() {
        photograph?.cancel()
        desk.stop()
    }
}
