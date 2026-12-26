import AppKit
import OpenDiveCore
import OpenDiveMac
import OpenDiveSession

/// What the bar itself knows: its form, the text being written and what it has to say about itself. Everything about
/// the task comes from the session.
@MainActor @Observable final class BarModel {
    enum Form { case hidden, small, full }
    struct Notice {
        var text: String
        var button: (title: String, act: @MainActor () -> Void)?
        /// They closed it without the button.
        var refused: @MainActor () -> Void = {}
    }

    let app: AppContext
    var form = Form.hidden
    /// They speak, so there is nothing to read or to write: the small sign is enough, or whatever they chose for that.
    private(set) var isQuiet = false
    /// What is on the screen.
    var shown: Form { form == .small && isQuiet && app.preferences.value.voiceLook == .hidden ? .hidden : form }
    var text = ""
    /// While a task runs the field shows only when the person wants to say something.
    var isWriting = false
    var notice: Notice?
    var hasKeyboard = false
    /// What the last task did, in the order it happened.
    private(set) var steps: [ActionRecord] = []

    @ObservationIgnored weak var field: NSTextField?
    @ObservationIgnored weak var panel: FloatingPanel?
    /// The bar has a new size, or was let go somewhere.
    @ObservationIgnored var moved: () -> Void = {}
    /// When the agent last paused because of the person, and when the bar last took the keyboard.
    @ObservationIgnored private var pausedAt = -1.0
    @ObservationIgnored private var keyboardAt = -1.0

    init(_ app: AppContext) { self.app = app }

    var state: SessionState { app.session.state }
    /// Who speaks has no use for it, but what they had typed already stays in sight.
    var showsField: Bool { state.phase == .listening ? isWriting || hasWords : !state.hasTask || isWriting }
    var hasWords: Bool { !text.allSatisfy(\.isWhitespace) }

    // MARK: The window

    /// Opens the bar for typing.
    func write() {
        (form, isWriting, isQuiet) = (.full, true, false)
        guard let panel else { return }
        // Draws the field now, so that the first key already finds it.
        panel.contentView?.layoutSubtreeIfNeeded()
        if panel.isThere { panel.orderFrontRegardless() } else { moved(); panel.appear() }
        keyboardAt = Self.now
        panel.makeKey()
        if let field { panel.makeFirstResponder(field) }
    }

    /// All of it, to read. The keyboard stays where it is.
    func open() { (form, isQuiet) = (.full, false) }

    func putAway() {
        (isWriting, isQuiet) = (false, false)
        panel?.giveKeyboardBack()
        // Without the bar nobody would see that the microphone is open.
        if !state.hasTask, state.input == .voice { app.session.send(.use(.typing)) }
        form = state.hasTask ? .small : .hidden
    }

    /// Escape: back to what the person was doing. With a task running the agent has paused, as after every Escape.
    func escape() {
        guard !state.hasTask else { isWriting = false; panel?.giveKeyboardBack(); return }
        dismiss()
        putAway()
    }

    func dismiss() {
        if state.ending != nil || Face(state).outline == .triangle { app.session.send(.dismiss) }
    }

    func resized(_ size: CGSize) {
        panel?.wanted = size
        moved()
    }

    /// The place nearest to where the bar was let go. When that is the place it had, nothing else would bring it back.
    func dropped() -> Preferences.BarPlace {
        guard let panel, let screen = panel.screen else { return app.preferences.value.barPlace }
        let place = BarPosition(screen).nearest(to: panel.frame.midX, size: panel.frame.size)
        moved()
        return place
    }

    /// What went wrong is mostly a missing step of the first run, or a key.
    var isSetUp: Bool { app.preferences.value.consent != nil && !lacksPermission }
    /// Nil desktop: a test that only draws.
    var lacksPermission: Bool { app.desktop != nil && (Permissions.accessibility == .none || !Permissions.screenRecording) }
    func fix() { app.show(isSetUp ? .settings(.model) : .setup) }

    // MARK: Asking

    /// Return starts a task or corrects the one that runs. ⌘Return waits for its turn.
    func send(afterThis: Bool = false) {
        let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty else { return }
        let waits = afterThis && state.hasTask
        app.session.send(waits ? .enqueue(said) : .submit(said))
        // Opening the bar and typing paused the agent. Somebody who only adds to the queue did not want to hold it up.
        if waits, state.phase == .paused(.takeover), pausedAt > keyboardAt - 1 { app.session.send(.resume) }
        (text, isWriting, notice) = ("", false, nil)
        panel?.giveKeyboardBack()
    }

    /// The microphone, or back to the keyboard. Before the first time the person has to agree.
    func switchInput(refused: @escaping @MainActor () -> Void = {}) {
        guard state.input == .typing else {
            app.session.send(.use(.typing))
            return write()
        }
        guard app.preferences.value.voiceConsent != nil else {
            notice = Notice(text: VoiceProblem.notAgreed.text, button: ("Allow Voice", { [weak self] in
                self?.app.preferences.value.agreeToVoice()
                self?.listen()
            }), refused: refused)
            return
        }
        listen()
    }

    /// The talk key is down. What was being typed stays.
    func listenWithKey() {
        isKeyDown = true
        notice = nil
        beQuiet()
    }

    /// The keyboard goes back to the app in front. Nobody types while they speak.
    private func listen() {
        (notice, isWriting) = (nil, false)
        beQuiet()
        app.session.send(.use(.voice))
        panel?.giveKeyboardBack()
    }

    /// Nobody may be heard without seeing it, so until then the sign stays, whatever else happens.
    func keyCameUp() {
        isKeyDown = false
        if isQuiet { leaveSoon(state) }
    }
    @ObservationIgnored private var isKeyDown = false

    private func beQuiet() {
        leaving?.cancel()
        let small = app.preferences.value.voiceLook != .bar
        (isQuiet, form) = (true, small ? .small : state.hasTask && form != .full ? .small : .full)
    }

    func note(_ new: SessionState) {
        let old = last
        last = new
        if new.ending == nil { if !steps.isEmpty { steps = [] } } else if old.ending != new.ending { readSteps() }
        if new.phase == .paused(.takeover) { if pausedAt < 0 { pausedAt = Self.now } } else { pausedAt = -1 }
        if new.phase == .listening { notice = nil }
        // Something that only words can explain, or that has a button.
        if isQuiet, new.voiceProblem.map({ $0 != .nothingHeard }) ?? false || new.isBroken, old.voiceProblem != new.voiceProblem || !old.isBroken { open() }
        if isQuiet { leaveSoon(new) }
    }
    @ObservationIgnored private var last = SessionState()

    /// A sign that came with the voice goes by itself, once there is nothing more to it.
    private func leaveSoon(_ now: SessionState) {
        leaving?.cancel()
        guard !isKeyDown, !now.hasTask, now.input == .typing, now.understanding == nil, now.phase == .idle, !hasKeyboard, notice == nil else { return }
        // Without an ending, what was said begins in a moment.
        let wait: Duration = switch now.ending { case .completed?: .seconds(3); case .stopped?: .seconds(1.6); case nil where now.voiceProblem != nil: .seconds(2); case nil: .milliseconds(500); default: .seconds(8) }
        leaving = Task { [weak self] in
            guard (try? await Task.sleep(for: wait)) != nil, let self, isQuiet, !hasKeyboard else { return }
            (form, isQuiet) = (.hidden, false)
        }
    }
    @ObservationIgnored private var leaving: Task<Void, Never>?

    /// The log's newest line without an app says how the task ended, and the steps before it go back to the end of the one before.
    private func readSteps() {
        guard let history = app.history else { return }
        Task {
            let all = await history.records(), mine = all.drop { !$0.app.isEmpty }.dropFirst().prefix { !$0.app.isEmpty }
            if app.session.state.ending != nil { steps = mine.reversed() }
        }
    }

    private static var now: Double { ProcessInfo.processInfo.systemUptime }
}

extension SessionState { fileprivate var isBroken: Bool { if case .failed = phase { true } else { false } } }
