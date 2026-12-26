import AppKit
import OpenDiveCore

/// The agent's cursor, its words and its marks, over everything else on the screen.
final class OverlayPart: AppPart {
    private let app: AppContext
    private(set) var overlay: Overlay?
    private var timer = ReplyTimer(), wake: Task<Void, Never>?

    init(_ app: AppContext) { self.app = app }

    func launch() {
        overlay = Overlay { [weak self] id in self?.clear(id) }
        watch()
    }

    func show(_ place: AppPlace) -> Bool { false }

    private func watch() {
        let state = withObservationTracking { app.session.state } onChange: { [weak self] in Task { @MainActor in self?.watch() } }
        update(state)
    }

    private func update(_ state: SessionState) {
        if state.reply.isEmpty { timer.reset() }
        var content = OverlayContent(state)
        content.reply = timer.show(content.reply)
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

    private func clear(_ id: Mark.ID) {
        guard id == OverlayLayout.replyID else { return app.session.send(.erase(id)) }
        timer.dismiss()
        update(app.session.state)
    }
}
