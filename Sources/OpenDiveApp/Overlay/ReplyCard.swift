import AppKit
import OpenDiveCore
import OpenDiveMac
import SwiftUI

/// What the agent says, in a corner of the screen, where it covers nothing it works on. While a task runs, clicks go through it.
@MainActor final class ReplyCard {
    let panel = FloatingPanel("\(Brand.name) says")
    private let model = Model(), isMacAsking: @MainActor () -> Bool
    private var place = Preferences.ReplyPlace.bottomRight, watch: Task<Void, Never>?, isSilent = false
    var onClose: @MainActor () -> Void = {}
    /// Whether the mouse rests on it. Somebody may be reading.
    var isRead: Bool { model.isOver }
    /// It has let go of the mouse.
    var onLeave: @MainActor () -> Void = {}

    @Observable final class Model {
        var text = ""
        var face: Face?
        var canClose = false
        @ObservationIgnored var isOver = false
    }

    init(isMacAsking: @escaping @MainActor () -> Bool = { SystemQuestion.isShown }) {
        self.isMacAsking = isMacAsking
        // Like the pointer: the model shall see what is behind it.
        panel.sharingType = .none
        panel.level = NSWindow.Level(FloatingPanel.level.rawValue - 1)
        let view = FirstClickView(rootView: ReplyView(model: model, close: { [weak self] in self?.model.isOver = false; self?.onClose() }, hover: { [weak self] over in
            self?.model.isOver = over
            if !over { self?.onLeave() }
        }, resized: { [weak self] in self?.resized($0) }))
        view.sizingOptions = []
        panel.contentView = view
    }

    /// `cursor`: where the agent is about to click. Nobody can watch that through a card.
    func show(_ text: String?, _ face: Face? = nil, at wanted: Preferences.ReplyPlace, canClose: Bool, cursor: Point<ScreenSpace>?) {
        guard let text, !text.isEmpty, wanted != .hidden else { return hide() }
        if model.text != text { model.text = text }
        if model.face != face { model.face = face }
        if model.canClose != canClose { model.canClose = canClose }
        if !canClose { model.isOver = false }
        var new = wanted
        if let cursor, let top = NSScreen.screens.first?.frame.maxY, let frame = frame(wanted), frame.insetBy(dx: -16, dy: -16).contains(NSPoint(x: cursor.x, y: top - cursor.y)) { new = wanted == .bottomLeft ? .bottomRight : .bottomLeft }
        if new != place { place = new; settle() }
        appear()
        let letsThrough = !canClose
        if panel.ignoresMouseEvents != letsThrough { panel.ignoresMouseEvents = letsThrough; tell() }
        guard watch == nil else { return }
        // A card beside a permission box of macOS could say "click Allow", with our name on it.
        watch = Task { [weak self] in
            while (try? await Task.sleep(for: .milliseconds(400))) != nil {
                guard let self else { return }
                let asks = isMacAsking()
                if asks != isSilent { isSilent = asks; if asks { panel.vanish() } else { appear() } }
            }
        }
    }

    func hide() {
        watch?.cancel()
        (watch, model.isOver) = (nil, false)
        guard panel.isThere else { return }
        panel.vanish(to: side)
        tell()
    }

    private var side: CGVector { CGVector(dx: place == .bottomLeft ? -28 : 28, dy: 0) }
    private func appear() {
        isSilent = isMacAsking()
        guard !isSilent, !panel.isThere, panel.wanted != .zero else { return }
        settle()
        panel.appear(from: side)
        tell()
    }
    private func resized(_ size: CGSize) {
        panel.wanted = size
        settle()
        if !model.text.isEmpty, watch != nil { appear() }
    }
    private func frame(_ place: Preferences.ReplyPlace) -> NSRect? {
        guard let area = NSScreen.main?.visibleFrame else { return nil }
        let size = panel.wanted
        return NSRect(x: place == .bottomLeft ? area.minX + 16 : area.maxX - 16 - size.width, y: area.minY + 16, width: size.width, height: size.height)
    }
    private func settle() { if let frame = frame(place) { panel.go(to: frame) } }
    /// The driver has to know which windows are ours and take clicks.
    private func tell() { NotificationCenter.default.post(name: ClearPanel.didChange, object: panel) }
}

private struct ReplyView: View {
    let model: ReplyCard.Model, close: () -> Void, hover: (Bool) -> Void, resized: (CGSize) -> Void
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                AppMark(size: 18)
                Text(verbatim: model.face?.name ?? Brand.name).font(.strong)
                Spacer(minLength: 0)
                if model.canClose { RoundButton(symbol: "xmark", name: "Close", size: 20, act: close) }
            }
            .frame(height: 20)
            // Plain text: it comes from a model, and is never a button or a link.
            Text(verbatim: model.text).font(.words).lineSpacing(2).lineLimit(12).truncationMode(.tail).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).id(model.text).transition(.opacity)
        }
        .padding(.leading, 13).padding(.trailing, 10).padding(.top, 9).padding(.bottom, 12)
        .frame(width: 320)
        .animation(isStill ? nil : Look.soft, value: model.text)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resized($0) }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .onSheet()
        .onHover(perform: hover)
        .accessibilityElement(children: .contain).accessibilityLabel("\(Brand.name) says")
    }
}
