import AppKit
import OpenDiveCore
import SwiftUI

/// The words of a question. Ours are written here; everything from the screen or a model is cleaned, marked with where it
/// comes from, and stands in a box of its own, so that none of it can pass for one of ours.
@MainActor struct QuestionText {
    struct Row: Hashable { var name: String, value: String, origin: RiskAssessment.Detail.Origin }

    var title: String, place: String, reason: String, rows: [Row], warning: String?, consequence: String?

    init(_ q: ApprovalRequest) {
        title = switch q.risk.kind {
        case .send: "Send this?"
        case .pay: "Pay this?"
        case .delete: "Delete this?"
        case .edit: "Change this?"
        case .security: "Change a security setting?"
        case .credentials: "Use a password or key?"
        case .install: "Open or install this?"
        case .terminal: "Run this command?"
        case .sharing: "Give others access?"
        case .upload: "Send this file away?"
        case .terms: "Agree to these terms?"
        case .none, .captcha, .ownWindow, .unknown: "Go on with this step?"
        }
        place = "“\(Self.inner(ScreenText.clean(q.app.name, limit: 60)))”"
        reason = Self.quotedOnce(ScreenText.clean(q.risk.reason))
        rows = [Self.step(q)] + q.risk.details.map { Row(name: Self.name($0.name), value: ScreenText.clean($0.value), origin: $0.origin) }
        warning = q.warning.map { ScreenText.clean($0) }
        consequence = q.risk.consequence.map { ScreenText.clean($0) }
    }

    /// What will be done if they say yes.
    private static func step(_ q: ApprovalRequest) -> Row {
        let on = Self.inner(ScreenText.clean(q.targetLabel ?? "")), target = on.isEmpty ? "a place without a name" : "“\(on)”"
        // A new line sends or runs what stands before it, so it has to be seen.
        func typed(_ s: String) -> String { "“\(Self.inner(ScreenText.clean(s.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: " ↩ "))))”" }
        let (what, origin): (String, RiskAssessment.Detail.Origin) = switch q.action {
        case .click(_, let button, let count, let modifiers):
            ((button == .left ? "Click" : "\(button.rawValue.capitalized)-click") + (count > 1 ? " \(count) times on " : " ") + target + (modifiers.isEmpty ? "" : " with \(ShortcutCheck.text(modifiers)) held"), .screen)
        case .hover: ("Point at \(target)", .screen)
        case .drag: ("Drag \(target)", .screen)
        case .scroll: ("Scroll \(target)", .screen)
        case .type(let text, _): ("Type \(typed(text))" + (on.isEmpty ? "" : " into \(target)"), .model)
        case .setValue(_, let text): ("Set \(target) to \(typed(text))", .model)
        case .key(let key, let modifiers): ("Press \(ShortcutCheck.text(.init(key: key, modifiers: modifiers)))" + (on.isEmpty ? "" : " in \(target)"), .model)
        case .openApp(let name): ("Open “\(ScreenText.clean(name))”", .model)
        case .openURL(let url): ("Open \(ScreenText.clean(url.absoluteString))", .model)
        case .wait: ("Wait", .model)
        }
        return Row(name: "Step", value: what, origin: origin)
    }

    /// So that nothing ends the quotation it stands in and goes on in our words.
    private static func inner(_ s: String) -> String { String(s.map { "“”„‟«»".contains($0) ? "'" : $0 }) }

    /// A reason is ours, and quotes one label.
    private static func quotedOnce(_ s: String) -> String {
        guard let from = s.firstIndex(of: "“"), let to = s.lastIndex(of: "”"), from < to else { return s }
        let start = s.index(after: from)
        return s[..<start] + inner(String(s[start..<to])) + s[to...]
    }

    private static func name(_ s: String) -> String {
        typealias Name = RiskAssessment.Detail.Name
        switch s {
        case Name.recipient: return "To"
        case Name.shownRecipient: return "To, as shown"
        case Name.payee: return "Paid to"
        case Name.option: return "Choice"
        case Name.shown: return "Also there"
        default:
            let s = ScreenText.clean(s, limit: 40)
            return s.prefix(1).uppercased() + s.dropFirst()
        }
    }

    /// Read out when the question appears.
    var spoken: String { "Needs your OK. \(title) \(rows[0].value) in \(place)." }
}

extension Color {
    /// For whatever did not come from the person. The system's orange is too pale for small text on a light sheet.
    fileprivate static let foreign = Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .systemOrange : NSColor(red: 0.64, green: 0.3, blue: 0, alpha: 1) })
}

extension RiskAssessment.Detail.Origin {
    var mark: (text: String, symbol: String) {
        switch self {
        case .user: ("from you", "person.fill")
        case .screen: ("read from the screen", "display")
        case .model: ("written by the AI", "sparkles")
        }
    }
}

struct ApprovalView: View {
    let model: ApprovalModel
    static let width = 460.0
    private static let tallest = 300.0
    @State private var height = 0.0

    var body: some View {
        Group { if let question = model.question { content(question, QuestionText(question.request)) } }
            .onSheet()
            .tint(Look.fill)
            .focusEffectDisabled()
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { model.resized($0) }
    }

    private func content(_ q: SessionState.Question, _ text: QuestionText) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 13) {
                Badge(face: Face(SessionState.reviewing), size: 40)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: text.title).font(.system(size: 19, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text(verbatim: "\(Brand.name) needs your OK in \(text.place): \(text.reason).").font(.system(size: 12.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let warning = text.warning { Warning(text: warning) }
                    VStack(spacing: 0) {
                        ForEach(Array(text.rows.enumerated()), id: \.offset) { i, row in
                            if i > 0 { Look.line.frame(height: 1).padding(.leading, 12) }
                            DetailRow(row: row)
                        }
                    }
                    .background(Look.card, in: .rect(cornerRadius: 12, style: .continuous))
                    .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Look.line, lineWidth: 0.5) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(max(height, 40), Self.tallest))
            if height > Self.tallest { Label("There is more. Scroll to read all of it.", systemImage: "arrow.down.circle.fill").font(.system(size: 12, weight: .medium)) }
            if let consequence = text.consequence {
                Label { Text(verbatim: consequence).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red) }.font(.system(size: 12.5, weight: .medium))
            }
            answers(q)
            HStack(spacing: 4) {
                Text(verbatim: model.hint).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button { model.askForProof(remember: false) } label: { Label("Use Touch ID or Password…", systemImage: "touchid") }.buttonStyle(.plain).foregroundStyle(Look.accent).fixedSize()
            }
            .font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: Self.width)
    }

    private func answers(_ q: SessionState.Question) -> some View {
        HStack(spacing: 8) {
            Answer(title: "Don’t Allow", model: model, spokenHint: "Nothing is done.", reply: .denied)
            Spacer(minLength: 0)
            if q.mayRemember {
                Answer(title: "Always Allow", model: model, spokenHint: "Asks for Touch ID or your password. The same kind of step to the same people is then not asked again for up to a day.", reply: .approved(.click, remember: true))
                    .help("Not asked again for the same kind of step in this app and to the same people, for up to a day")
            }
            Answer(title: "Allow Once", model: model, isMain: true, spokenHint: "Asks for Touch ID or your password.", reply: .approved(.click))
        }
        .opacity(model.isReady ? 1 : 0.45)
        .animation(.easeOut(duration: 0.15), value: model.isReady)
    }
}

extension SessionState {
    fileprivate static let reviewing = { var s = SessionState(); s.phase = .review; return s }()
}

private struct Warning: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("The AI service warns about this step", systemImage: "exclamationmark.triangle.fill").font(.system(size: 12, weight: .semibold))
            Text(verbatim: "“\(text)”").font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.16), in: .rect(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The name on the left, on the right what it is and, below that, where it comes from.
private struct DetailRow: View {
    let row: QuestionText.Row
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: row.name).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(width: 84, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: row.value).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 4) { Image(systemName: row.origin.mark.symbol).font(.system(size: 9, weight: .semibold)); Text(verbatim: row.origin.mark.text) }
                    .font(.system(size: 10.5)).foregroundStyle(row.origin == .user ? Color.secondary : .foreign)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(row.name), \(row.origin.mark.text): \(row.value)")
    }
}

/// Looks like a button and is one for VoiceOver, but only `PressArea` decides whether it was pressed.
private struct Answer: View {
    let title: String, model: ApprovalModel
    var isMain = false
    let spokenHint: String, reply: ApprovalAnswer
    @State private var isPressed = false

    var body: some View {
        PillFace(isMain: isMain, height: 34, isPressed: isPressed) { Text(verbatim: title).fixedSize() }
            .accessibilityHidden(true)
            .overlay { PressArea(name: title, hint: spokenHint, model: model, reply: reply, isPressed: $isPressed) }
    }
}

/// The only way to answer with the mouse. An accessibility press has no event that could be looked at, so it may say
/// no, but for a yes the person has to prove that they are there.
struct PressArea: NSViewRepresentable {
    let name: String, hint: String, model: ApprovalModel, reply: ApprovalAnswer
    @Binding var isPressed: Bool

    /// Set, not overridden: macOS may ask for these on any thread, and an override that belongs to the main one ends the app.
    func makeNSView(context: Context) -> Area {
        let view = Area()
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.button)
        return view
    }
    func updateNSView(_ view: Area, context: Context) {
        view.area = self
        view.setAccessibilityLabel(name)
        view.setAccessibilityHelp(hint)
    }

    final class Area: NSView {
        var area: PressArea?
        /// The question it was pressed on. This view stays when the next one comes, and a release alone is no answer to that.
        private var pressedOn: SessionState.Question?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { press(area.flatMap { $0.model.accepts(event) ? $0.model.question : nil }) }
        override func mouseUp(with event: NSEvent) {
            let question = pressedOn
            press(nil)
            guard let question, let area, area.model.question == question, area.model.accepts(event), bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            area.model.answer(area.reply)
        }
        private func press(_ question: SessionState.Question?) { pressedOn = question; area?.isPressed = question != nil }

        nonisolated override func accessibilityPerformPress() -> Bool {
            Task { @MainActor in
                guard let area else { return }
                if case .approved(_, let remember) = area.reply { area.model.askForProof(remember: remember) } else { area.model.answer(.denied) }
            }
            return true
        }
    }
}
