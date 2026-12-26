import AppKit
import Carbon.HIToolbox
@preconcurrency import LocalAuthentication
import OpenDiveCore
import OpenDiveMac

/// Asks the person before a risky step (S-18). Only a real mouse or keyboard can say yes, or Touch ID and the password,
/// which macOS checks itself. Whatever a program sends does nothing, ours included.
@MainActor @Observable final class ApprovalModel {
    /// The time after it appears in which nothing counts. A click that was on its way to something else lands in it.
    static let deaf = 0.6
    private(set) var question: SessionState.Question?
    private(set) var isReady = false
    /// Why the last try did nothing.
    private var refusal: String?
    /// Before the shortcut has brought the keyboard here, keys go to the app in front. ⌘↩ sends the letter in some of them.
    var hasKeyboard = false
    var shortcut = ""

    /// What is needed for a yes.
    var hint: String {
        refusal ?? (!allowsKeyboard ? "This one needs a click, Touch ID or your password." : hasKeyboard ? "⌘↩ allows it, Esc does not." : "\(shortcut) lets you answer with the keyboard.")
    }

    @ObservationIgnored var resized: (CGSize) -> Void = { _ in }
    /// Takes the window away at once: what is under it may be what was approved.
    @ObservationIgnored var closed: () -> Void = {}
    /// Asks macOS whether the owner is there. Replaced in tests.
    @ObservationIgnored var prove: @MainActor (_ reason: String) async -> Bool = ApprovalModel.askTheOwner
    /// On the clock that events carry, so that one which waited for a busy moment to pass is as old as it really is.
    /// Nil until the question is on the screen.
    @ObservationIgnored private(set) var readyAt: Double?
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// They wrote a text here, so they think that the bar has the keyboard.
    @ObservationIgnored private var isWrittenIn = false
    @ObservationIgnored private let send: (SessionState.Question.ID, ApprovalAnswer) -> Void

    init(send: @escaping (SessionState.Question.ID, ApprovalAnswer) -> Void) { self.send = send }

    var allowsKeyboard: Bool { question?.request.risk.tier == .confirm && !isWrittenIn }

    func ask(_ new: SessionState.Question?) {
        asking?.cancel()
        (asking, question, isReady, readyAt, isWrittenIn, refusal) = (nil, new, false, nil, false, nil)
    }

    /// Also when it has moved: a button that slides under the pointer catches a click that was meant for something else.
    func appeared() {
        let ready = ProcessInfo.processInfo.systemUptime + Self.deaf
        (readyAt, isReady) = (ready, false)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.deaf))
            if self?.readyAt == ready { self?.isReady = true }
        }
    }

    /// Whether the person made this event, after they could have read the question.
    func accepts(_ event: NSEvent) -> Bool {
        guard let readyAt, event.timestamp >= readyAt else { return false }
        guard let sent = event.cgEvent, PersonInput.isHardware(sent) else {
            refusal = "That came from a program, not from your mouse or keyboard, so it was ignored."
            return false
        }
        return true
    }

    /// ⌘↩ after a text means "do it afterwards" in the bar, and must not mean yes here.
    func wrote() {
        isWrittenIn = true
        refusal = "You were writing, so ⌘↩ does not count here. A click does, or Touch ID or your password."
    }

    func answer(_ answer: ApprovalAnswer) {
        guard let id = question?.id else { return }
        ask(nil)
        closed()
        send(id, answer)
    }

    func askForProof(remember: Bool) {
        guard let question, asking == nil else { return }
        let text = QuestionText(question.request)
        asking = Task { [weak self, prove] in
            let isThere = await prove("\(remember ? "always allow this kind of" : "allow this") step in \(text.place): \(ScreenText.clean(text.rows[0].value, limit: 80))")
            guard let self, !Task.isCancelled, self.question?.id == question.id else { return }
            asking = nil
            if isThere { answer(.approved(.touchID, remember: remember)) } else { refusal = "Not confirmed, so nothing was done." }
        }
    }

    private static func askTheOwner(_ reason: String) async -> Bool {
        let context = LAContext()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in done.resume(returning: ok) } }
        } onCancel: { context.invalidate() }
    }
}

final class ApprovalPanel: FloatingPanel {
    private let model: ApprovalModel

    init(_ model: ApprovalModel) {
        self.model = model
        super.init("\(Brand.name) needs your OK")
        level = NSWindow.Level(Self.level.rawValue + 1)
        // Other programs get no picture of it. Ours leaves out all our windows.
        sharingType = .none
        contentView = FirstClickView(rootView: ApprovalView(model: model))
        model.closed = { [weak self] in self?.orderOut(nil) }
        NotificationCenter.default.addObserver(self, selector: #selector(moved), name: NSWindow.didMoveNotification, object: self)
    }

    /// Any program that may use accessibility can put it somewhere else.
    @objc private func moved() { if model.readyAt != nil { model.appeared() } }

    override func sendEvent(_ event: NSEvent) { if event.type != .keyDown || !takes(event) { super.sendEvent(event) } }
    /// ⌘ keys come here first, and others when nothing in the window wanted them.
    override func performKeyEquivalent(with event: NSEvent) -> Bool { isKeyWindow && takes(event) }

    /// True when the key goes no further: it answered, or it did not come from the person. Return alone does nothing,
    /// because it may have been meant for the app in front.
    private func takes(_ event: NSEvent) -> Bool {
        guard !event.isARepeat, model.accepts(event) else { return true }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        switch (Int(event.keyCode), modifiers) {
        case (kVK_Escape, []): model.answer(.denied)
        case (kVK_Return, .command) where model.allowsKeyboard: model.answer(.approved(.keyboard))
        default:
            if modifiers.isDisjoint(with: [.command, .control]), event.characters?.first.map({ $0.isLetter || $0.isNumber }) ?? false { model.wrote() }
            return false
        }
        return true
    }
}
