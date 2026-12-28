import AppKit
import OpenDiveCore

/// The agent's cursor, its words and its marks, over everything else on the screen.
final class OverlayPart: AppPart {
    private let app: AppContext
    private(set) var overlay: Overlay?
    /// What it says stands in a corner. Its marks stay where they point.
    private(set) var card: ReplyCard?
    private var timer = CardTimer(), wake: Task<Void, Never>?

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
        let state = withObservationTracking { _ = (app.preferences.value.replyPlace, app.session.activity, bar?.model.form); return app.session.state } onChange: { [weak self] in Task { @MainActor in self?.watch() } }
        update(state)
    }

    private func update(_ state: SessionState) {
        overlay?.pace = app.preferences.value.pace
        overlay?.show(OverlayContent(state))
        tell(state)
        wake?.cancel()
        wake = timer.next().map { end in
            Task { [weak self] in
                guard (try? await Task.sleep(until: end, clock: .continuous)) != nil, let self else { return }
                update(app.session.state)
            }
        }
    }

    /// Everything is said in one place: in the bar while that is open, else here.
    private func tell(_ state: SessionState) {
        let isInBar = bar?.model.form == .full && bar?.bar.isThere == true
        let content = timer.show(isInBar ? nil : CardContent(state, activity: app.session.activity), isRead: card?.isRead ?? false)
        card?.show(content, at: app.preferences.value.replyPlace, canClose: !state.hasTask, cursor: state.hasTask ? state.cursor?.at : nil)
    }
    private var bar: BarPart? { app.parts.lazy.compactMap { $0 as? BarPart }.first }

    private func clear(_ id: Mark.ID) {
        guard id == OverlayLayout.replyID else { return app.session.send(.erase(id)) }
        timer.dismiss()
        update(app.session.state)
    }
}
