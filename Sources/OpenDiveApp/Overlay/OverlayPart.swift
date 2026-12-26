import AppKit
import OpenDiveCore

/// The agent's cursor, its words and its marks, over everything else on the screen.
final class OverlayPart: AppPart {
    private let app: AppContext
    private(set) var overlay: Overlay?
    /// What it says stands in a corner. Its marks stay where they point.
    private(set) var card: ReplyCard?
    private var timer = ReplyTimer(), wake: Task<Void, Never>?

    init(_ app: AppContext) { self.app = app }

    func launch() {
        overlay = Overlay { [weak self] id in self?.clear(id) }
        card = ReplyCard()
        card?.onClose = { [weak self] in self?.clear(OverlayLayout.replyID) }
        card?.onLeave = { [weak self] in if let self { update(app.session.state) } }
        watch()
    }

    func show(_ place: AppPlace) -> Bool { false }

    private func watch() {
        let state = withObservationTracking { _ = (app.preferences.value.replyPlace, bar?.model.form); return app.session.state } onChange: { [weak self] in Task { @MainActor in self?.watch() } }
        update(state)
    }

    private func update(_ state: SessionState) {
        if state.reply.isEmpty, state.ending == nil { timer.reset() }
        var content = OverlayContent(state)
        tell(state, content.reply)
        content.reply = nil
        overlay?.pace = app.preferences.value.pace
        overlay?.show(content)
        wake?.cancel()
        wake = timer.next().map { end in
            Task { [weak self] in
                guard (try? await Task.sleep(until: end, clock: .continuous)) != nil, let self else { return }
                update(app.session.state)
            }
        }
    }

    /// How a task ended is said here too, unless the bar already says it.
    private func tell(_ state: SessionState, _ reply: OverlayLayout.Reply?) {
        let face = state.phase == .idle ? state.ending.map(Face.init) : nil, isInBar = face != nil && bar?.model.form == .full
        let text = face.flatMap { state.ending == .stopped ? nil : $0.title } ?? reply?.text
        let shown = isInBar ? nil : timer.show(text.map { .init(text: $0, color: nil) })
        // A long task says many things. Only the newest is news, and the bar and the history have the rest.
        let words = (shown?.text ?? (card?.isRead ?? false ? text : nil)).map { face == nil ? Face.lines($0).split(separator: "\n").last.map(String.init) ?? $0 : $0 }
        card?.show(words.map(Face.lines), face, at: app.preferences.value.replyPlace, canClose: !state.hasTask, cursor: state.hasTask ? state.cursor?.at : nil)
    }
    private var bar: BarPart? { app.parts.lazy.compactMap { $0 as? BarPart }.first }

    private func clear(_ id: Mark.ID) {
        guard id == OverlayLayout.replyID else { return app.session.send(.erase(id)) }
        timer.dismiss()
        update(app.session.state)
    }
}
