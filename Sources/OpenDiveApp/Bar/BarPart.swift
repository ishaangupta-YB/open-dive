import AppKit
import Carbon.HIToolbox
import OpenDiveCore
import OpenDiveMac
import SwiftUI

/// The command bar and the question before a risky step: two windows of one kind, steered by one state.
final class BarPart: AppPart {
    let model: BarModel, approval: ApprovalModel
    let bar = BarPanel("\(Brand.name) command bar"), question: ApprovalPanel
    private let app: AppContext
    private lazy var shortcut = GlobalShortcut(pressed: { [weak self] in self?.pressed() })
    private(set) lazy var talk = TalkKey { [weak self] in self?.speak($0) }
    /// Where the bar is now. It leaves the place the person chose while the agent works beneath it.
    private var place = Preferences.BarPlace.center
    private var last = SessionState(), lastShortcut: Preferences.Shortcut?, lastTalk: TalkKey.Key?, asked: SessionState.Question?

    init(_ app: AppContext) {
        self.app = app
        model = BarModel(app)
        approval = ApprovalModel { [session = app.session] in session.send(.answer($0, $1)) }
        question = ApprovalPanel(approval)
    }

    func launch() {
        MainMenu.install(app)
        (model.panel, bar.model) = (bar, model)
        model.moved = { [weak self] in self?.settle() }
        let view = FirstClickView(rootView: BarView(model: model))
        view.sizingOptions = [] // the bar takes its size from what is on it, see `settle`
        bar.contentView = view
        approval.resized = { [weak self] in self?.question.setSize($0); self?.placeQuestion() }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didChangeOcclusionStateNotification, ClearPanel.didChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(tellDriver), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(settle), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        // Whoever leaves the Mac has not finished a sentence, whatever the key says.
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(closeMicrophone), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(closeMicrophone), name: Notification.Name("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
        follow { [weak self] in if let self { obey(app.preferences.value) } }
        follow { [weak self] in if let self { react(to: app.session.state) } }
        warmUp()
        follow { [weak self] in if let self { arrange(model.shown, asking: approval.question != nil) } }
    }

    /// The first time a window is shown and a field is written in, macOS loads fonts, blur and input methods. That
    /// happens now, unseen, so that the first opening is as fast as all others.
    private func warmUp() {
        bar.contentView?.layoutSubtreeIfNeeded()
        bar.alphaValue = 0
        bar.orderFrontRegardless()
        if let field = model.field { bar.makeFirstResponder(field) }
        bar.displayIfNeeded()
        bar.orderOut(nil)
        bar.alphaValue = 1
    }

    func show(_ place: AppPlace) -> Bool {
        guard place == .bar else { return false }
        model.write()
        return true
    }

    // MARK: Shortcut

    /// Opens the bar for typing, and puts it away when it already has the keyboard. While a question waits, the
    /// keyboard goes there: that is how it can be answered without a mouse.
    private func pressed() {
        if question.isVisible {
            if question.isKeyWindow { question.giveKeyboardBack() } else { question.makeKeyAndOrderFront(nil) }
        } else if bar.isThere, bar.isKeyWindow { model.putAway() } else { model.write() }
    }

    /// The talk key. The bar shows that it listens, and leaves the keyboard where it is.
    private func speak(_ command: SessionCommand) {
        guard app.preferences.value.voiceConsent != nil else { return offerVoice(command) }
        if command == .talk { model.listenWithKey() } else { model.keyCameUp() }
        app.session.send(command)
    }

    /// Who holds the key and may not be heard yet is told so, until they say no to it once.
    private func offerVoice(_ command: SessionCommand) {
        guard command == .finishSpeaking, app.preferences.value.consent != nil, !app.preferences.defaults.bool(forKey: Self.refused) else { return }
        model.form = .full
        model.switchInput { [app] in app.preferences.defaults.set(true, forKey: Self.refused) }
    }
    private static let told = "toldAboutKey", refused = "refusedVoice"

    @objc private func closeMicrophone() {
        talk.cancel()
        if model.state.input == .voice { app.session.send(.use(.typing)) }
    }

    private func obey(_ preferences: Preferences) {
        // Until they agree to voice, a shortcut belongs to the other apps. fn is taken from nobody, and holding it asks them.
        let new = TalkKey.Key(preferences), talks: TalkKey.Key? = if preferences.voiceConsent == nil, case .shortcut = new { nil } else { new }
        if talks != lastTalk {
            lastTalk = talks
            let works = talk.set(talks)
            if preferences.voiceConsent != nil, let text = KeyConflict.text(for: preferences.talkKey), app.preferences.defaults.string(forKey: Self.told) != text {
                app.preferences.defaults.set(text, forKey: Self.told) // once is enough, Settings has it too
                model.notice = .init(text: text, button: ("Change Key…", { [app] in app.show(.settings(.voice)) }))
            }
            if case .shortcut(let key)? = talks, case let problem = ShortcutCheck.problem(with: key, current: key), !works || problem != nil || key == preferences.shortcut {
                var notice = BarModel.Notice(text: "\(ShortcutCheck.text(key)) is the key for speaking, but there is a problem. \((key == preferences.shortcut ? .bar : problem ?? .taken).text)")
                if let other = ShortcutCheck.suggestion(besides: preferences.shortcut, key) { notice.button = ("Use \(ShortcutCheck.text(other))", { [app] in app.preferences.value.talkShortcut = other }) }
                model.notice = notice
            }
        }
        if preferences.shortcut != lastShortcut {
            lastShortcut = preferences.shortcut
            approval.shortcut = ShortcutCheck.text(preferences.shortcut)
            let works = shortcut.set(preferences.shortcut), problem = ShortcutCheck.problem(with: preferences.shortcut, current: preferences.shortcut)
            model.notice = works && problem == nil ? nil : notice(about: preferences.shortcut, problem ?? .taken)
        }
        if place != preferences.barPlace {
            place = preferences.barPlace
            settle()
        }
    }

    private func notice(about shortcut: Preferences.Shortcut, _ problem: ShortcutCheck.Problem) -> BarModel.Notice {
        var notice = BarModel.Notice(text: "\(ShortcutCheck.text(shortcut)) opens this bar, but there is a problem. \(problem.text)")
        if let other = ShortcutCheck.suggestion(besides: shortcut, app.preferences.value.talkShortcut) { notice.button = ("Use \(ShortcutCheck.text(other))", { [app] in app.preferences.value.shortcut = other }) }
        return notice
    }

    // MARK: State

    private func react(to state: SessionState) {
        let old = last
        last = state
        model.note(state)
        if state.hasTask, !old.hasTask, !bar.isKeyWindow { model.isWriting = false }
        // What begins or ends while the bar is away has to be seen.
        if model.isQuiet {
            if model.form == .hidden, state.hasTask && !old.hasTask || state.ending != nil && old.ending == nil { model.form = .small }
        } else {
            if model.form == .hidden, state.hasTask && !old.hasTask || state.ending != nil && old.ending == nil { model.form = .full }
            if model.form == .small, !state.hasTask { model.form = .full }
        }
        if asked != state.question { // all of it: what they said yes to is what they read
            asked = state.question
            approval.ask(state.question)
        }
        avoid(state.phase == .working ? state.cursor?.at : nil)
        if Face(old).name != Face(state).name || state.ending != nil && old.ending != state.ending { announce(state, begins: state.hasTask && !old.hasTask) }
    }

    /// VoiceOver says it when the state changes, wherever the person is.
    private func announce(_ state: SessionState, begins: Bool = false) {
        let text = if let question = state.question { QuestionText(question.request).spoken + " Press \(ShortcutCheck.text(app.preferences.value.shortcut)) to go there." }
            else if state.phase == .idle, let ending = state.ending { Face(ending).spoken } else { Face(state).spoken }
        NSAccessibility.post(element: bar, notification: .announcementRequested, userInfo: [.announcement: begins && app.preferences.value.neverAsks ? text + ". Not asking before risky steps" : text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    // MARK: Windows

    private func arrange(_ form: BarModel.Form, asking: Bool) {
        if form == .hidden { bar.vanish() } else if !bar.isThere {
            settle()
            bar.appear()
        }
        if !asking { question.orderOut(nil) } else if approval.readyAt == nil {
            question.contentView?.layoutSubtreeIfNeeded()
            placeQuestion()
            question.orderFrontRegardless()
            approval.appeared()
        }
        tellDriver()
    }

    /// Every window of the app that takes clicks, those of other parts too: a click there is no takeover, and the driver
    /// must not even look at what is there.
    @objc private func tellDriver() {
        if model.hasKeyboard != bar.isKeyWindow { model.hasKeyboard = bar.isKeyWindow }
        if approval.hasKeyboard != question.isKeyWindow { approval.hasKeyboard = question.isKeyWindow }
        // The icon in the menu bar has a window too, with a number that means nothing to the window server.
        let ours = NSApp.windows.filter { $0.isVisible && !$0.ignoresMouseEvents }.compactMap { UInt32(exactly: $0.windowNumber) }
        OwnWindows.shared.set(Set(ours), haveKeyboard: bar.isKeyWindow || question.isKeyWindow)
    }

    private var position: BarPosition? { (bar.isThere ? bar.screen : NSScreen.main).map(BarPosition.init) }

    @objc private func settle() {
        guard let position else { return }
        bar.go(to: position.frame(place, size: bar.wanted), softly: model.state.reply.answer.isEmpty)
        placeQuestion()
    }

    /// The driver refuses to act on what lies under one of our windows, and the person wants to see it. So the bar
    /// steps aside, at once and only as often as it must, and goes home when nothing is being done.
    private func avoid(_ cursor: Point<ScreenSpace>?) {
        let home = app.preferences.value.barPlace
        var new = home
        if let cursor, let position, let top = NSScreen.screens.first?.frame.maxY {
            new = position.clear(of: NSPoint(x: cursor.x, y: top - cursor.y), now: place, wanted: home, size: bar.wanted)
        }
        guard new != place else { return }
        place = new
        settle()
    }

    /// Under the bar, or where the bar would be.
    private func placeQuestion() {
        guard let position else { return }
        let under = position.frame(place, size: question.frame.size), area = position.area
        let y = bar.isThere ? (bar.goal ?? bar.frame).minY - 8 - under.height : under.minY
        question.setFrameOrigin(NSPoint(x: under.minX, y: max(area.minY + 8, y)))
    }
}

/// Runs `work` now and whenever something it read has changed.
@MainActor func follow(_ work: @escaping @MainActor () -> Void) {
    withObservationTracking(work) { Task { @MainActor in follow(work) } }
}

/// Knows the keys that belong to the bar, wherever the caret is.
final class BarPanel: FloatingPanel {
    weak var model: BarModel?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let model, event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command else { return super.performKeyEquivalent(with: event) }
        if [kVK_Return, kVK_ANSI_KeypadEnter].contains(Int(event.keyCode)) { model.send(afterThis: true) }
        else if event.keyCode == KeyboardLayout.stroke(for: .character("d"), modifiers: .command)?.code { model.switchInput() }
        else { return super.performKeyEquivalent(with: event) }
        return true
    }
    override func cancelOperation(_ sender: Any?) { model?.escape() }
}
