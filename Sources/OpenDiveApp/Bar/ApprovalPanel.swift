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
    /// What is needed for a yes, or why the last try did nothing.
    private(set) var hint = ""

    @ObservationIgnored var resized: (CGSize) -> Void = { _ in }
    /// Takes the window away at once: what is under it may be what was approved.
    @ObservationIgnored var closed: () -> Void = {}
    /// Asks macOS whether the owner is there. Replaced in tests.
    @ObservationIgnored var prove: @MainActor (_ reason: String) async -> Bool = ApprovalModel.askTheOwner
    /// On the clock that events carry, so that one which waited for a busy moment to pass is as old as it really is.
    /// Nil until the question is on the screen.
    @ObservationIgnored private(set) var readyAt: Double?
    @ObservationIgnored private var asking: Task<Void, Never>?
    @ObservationIgnored private let send: (SessionState.Question.ID, ApprovalAnswer) -> Void

    init(send: @escaping (SessionState.Question.ID, ApprovalAnswer) -> Void) { self.send = send }

    var allowsKeyboard: Bool { question?.request.risk.tier == .confirm }

    func ask(_ new: SessionState.Question?) {
        asking?.cancel()
        (asking, question, isReady, readyAt) = (nil, new, false, nil)
        hint = allowsKeyboard ? "⌘↩ allows it, Esc does not." : "This one needs a click, Touch ID or your password."
    }

    func appeared() {
        let ready = ProcessInfo.processInfo.systemUptime + Self.deaf
        readyAt = ready
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.deaf))
            if self?.readyAt == ready { self?.isReady = true }
        }
    }

    /// Whether the person made this event, after they could have read the question.
    func accepts(_ event: NSEvent) -> Bool {
        guard let readyAt, event.timestamp >= readyAt else { return false }
        guard let sent = event.cgEvent, PersonInput.isHardware(sent) else {
            hint = "That came from a program, not from your mouse or keyboard, so it was ignored."
            return false
        }
        return true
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
            let isThere = await prove("allow this step in \(text.place): \(ScreenText.clean(text.rows[0].value, limit: 80))")
            guard let self, !Task.isCancelled, self.question?.id == question.id else { return }
            asking = nil
            if isThere { answer(.approved(.touchID, remember: remember)) } else { hint = "Not confirmed, so nothing was done." }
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
        level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        // Other programs get no picture of it. Ours leaves out all our windows.
        sharingType = .none
        contentView = FirstClickView(rootView: ApprovalView(model: model))
        model.closed = { [weak self] in self?.orderOut(nil) }
    }

    override func sendEvent(_ event: NSEvent) { if event.type != .keyDown || !takes(event) { super.sendEvent(event) } }
    /// ⌘ keys come here first, and others when nothing in the window wanted them.
    override func performKeyEquivalent(with event: NSEvent) -> Bool { takes(event) }

    /// True when the key goes no further: it answered, or it did not come from the person. Return alone does nothing,
    /// because it may have been meant for the app in front.
    private func takes(_ event: NSEvent) -> Bool {
        guard !event.isARepeat, model.accepts(event) else { return true }
        switch (Int(event.keyCode), event.modifierFlags.intersection([.command, .shift, .option, .control])) {
        case (kVK_Escape, []): model.answer(.denied)
        case (kVK_Return, .command) where model.allowsKeyboard: model.answer(.approved(.keyboard))
        default: return false
        }
        return true
    }
}
