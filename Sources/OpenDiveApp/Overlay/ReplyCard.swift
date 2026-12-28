import AppKit
import OpenDiveCore
import OpenDiveMac
import SwiftUI

/// What the agent does and what it answers, in a corner of the screen, where it covers nothing it works on. While a task runs,
/// clicks go through it. The line of activity may change; the answer below it only grows, and no line of it ever moves.
@MainActor final class ReplyCard {
    let panel = FloatingPanel("\(Brand.name) says")
    private let model = Model(), isMacAsking: @MainActor () -> Bool
    private var place = Preferences.ReplyPlace.bottomRight, watch: Task<Void, Never>?, isSilent = false, hangs = false
    var onClose: @MainActor () -> Void = {}
    /// Whether the mouse rests on it. Somebody may be reading.
    var isRead: Bool { model.isOver }
    /// It has let go of the mouse.
    var onLeave: @MainActor () -> Void = {}

    @Observable final class Model {
        var content = CardContent()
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
    func show(_ content: CardContent?, at wanted: Preferences.ReplyPlace, canClose: Bool, cursor: Point<ScreenSpace>?) {
        guard let content, wanted != .hidden else { return hide() }
        // While an answer arrives the card hangs from where its upper edge will be in the end, and grows downwards into the corner.
        // It stays there when the answer is whole. From the corner upwards every new line would push the others away.
        if content.answer.isEmpty { hangs = false } else if content.isOpen { hangs = true }
        if model.content != content { model.content = content }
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
        (watch, model.isOver, hangs) = (nil, false, false)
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
        if watch != nil { appear() }
    }
    private func frame(_ place: Preferences.ReplyPlace) -> NSRect? {
        guard let area = NSScreen.main?.visibleFrame else { return nil }
        let size = panel.wanted
        let y = area.minY + 16 + (hangs ? max(0, ReplyView.tallest - size.height) : 0)
        return NSRect(x: place == .bottomLeft ? area.minX + 16 : area.maxX - 16 - size.width, y: y, width: size.width, height: size.height)
    }
    private func settle() { if let frame = frame(place) { panel.go(to: frame, softly: false) } }
    /// The driver has to know which windows are ours and take clicks.
    private func tell() { NotificationCenter.default.post(name: ClearPanel.didChange, object: panel) }
}

private struct ReplyView: View {
    let model: ReplyCard.Model, close: () -> Void, hover: (Bool) -> Void, resized: (CGSize) -> Void
    private static let words = 340.0
    /// Head, the longest answer and the edges.
    static let tallest = words + 66

    var body: some View {
        let content = model.content, face = content.ending.map(Face.init)
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                AppMark(size: 18)
                // One line that is replaced where it stands. Nothing fades: a word that comes and goes is harder to read than one that is there.
                Text(verbatim: face?.name ?? (content.activity.isEmpty ? Brand.name : Face.clean(content.activity))).font(.strong).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
                if model.canClose, !content.answer.isEmpty { CopyButton(text: content.answer, size: 20) }
                if model.canClose { RoundButton(symbol: "xmark", name: "Close", size: 20, act: close) }
            }
            .frame(height: 20)
            if let face, content.answer.isEmpty {
                Text(verbatim: [face.title, face.hint].filter { !$0.isEmpty }.joined(separator: ". ")).font(.words).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            } else if !content.answer.isEmpty {
                AnswerScroll(tallest: Self.words) { AnswerView(content.answer, isOpen: content.isOpen) }.padding(.trailing, 3)
            }
        }
        .padding(.leading, 13).padding(.trailing, 10).padding(.top, 9).padding(.bottom, content.answer.isEmpty && face == nil ? 9 : 12)
        .frame(width: 380)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resized($0) }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .onSheet()
        .onHover(perform: hover)
        .accessibilityElement(children: .contain).accessibilityLabel("\(Brand.name) says")
    }
}
