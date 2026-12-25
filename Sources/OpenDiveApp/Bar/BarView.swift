import OpenDiveCore
import SwiftUI

struct BarView: View {
    let model: BarModel
    static let width = 480.0
    private var state: SessionState { model.state }

    var body: some View {
        Group { if model.form == .small { small } else { full } }
            .background { DragArea { model.app.preferences.value.barPlace = model.dropped() } }
            .onSheet()
            // macOS puts the ring on some button of a window that nobody is typing in.
            .focusEffectDisabled(!model.hasKeyboard)
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { model.resized($0) }
    }

    // MARK: Forms

    private var full: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if state.phase == .idle {
                    Badge(face: Face(state)).accessibilityHidden(false).accessibilityLabel(Face(state).name).allowsHitTesting(false)
                    RequestField(model: model, placeholder: "What should I do?")
                } else { Status(face: Face(state), detail: detail) }
                Controls(model: model)
            }
            .padding(14)
            if state.phase != .idle, model.showsField { field }
            if let notice = model.notice, model.showsField { NoticeRow(notice: notice) { model.notice = nil } }
            if let ending = state.ending, state.phase == .idle { EndingRow(ending: ending) { model.dismiss() } }
            if !state.queue.isEmpty { QueueRows(queue: state.queue, start: state.hasTask ? nil : { model.app.session.send(.resume) }) { model.app.session.send(.dequeue($0)) } }
            if state.hasTask || state.isRecording { Footer(state: state) }
        }
        .frame(width: Self.width)
    }

    /// The last thing the agent said while it works, else what it was asked.
    private var detail: String {
        guard state.phase == .working else { return Face(state).hint }
        return Face.lines(state.reply).split(separator: "\n").last.map(String.init) ?? state.instruction.map { "“\(Face.clean($0))”" } ?? ""
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 6) {
            RequestField(model: model, placeholder: state.hasTask ? "Correct it, or add something" : "What should I do?")
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            if state.hasTask { Text(verbatim: "↩ tells it now   ⌘↩ does it afterwards").font(.caption).foregroundStyle(.secondary).padding(.leading, 10).allowsHitTesting(false) }
        }
        .padding(.horizontal, 14).padding(.bottom, 12)
    }

    /// Put away while a task runs: what it is doing, and how to end it.
    private var small: some View {
        HStack(spacing: 8) {
            let face = Face(state)
            Badge(face: face, size: 22)
            Text(verbatim: state.phase == .working ? "\(face.name): \(face.title)" : face.name)
                .font(.system(size: 13, weight: .medium)).lineLimit(1).frame(maxWidth: 260).fixedSize(horizontal: true, vertical: false).allowsHitTesting(false)
            if let to = state.sendingTo { Image(systemName: "eye.fill").font(.system(size: 11)).foregroundStyle(.secondary).help(Footer.sending(to)).accessibilityLabel(Footer.sending(to)) }
            if state.isRecording { RecordingBadge(isSmall: true) }
            if state.hasTask { RoundButton(symbol: "stop.fill", name: "Stop", tint: .red, size: 24) { model.app.session.send(.stop) } }
            RoundButton(symbol: "chevron.down", name: "Show more", size: 24) { model.form = .full }
        }
        .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 7)
    }
}

/// The state in words beside its sign.
private struct Status: View {
    let face: Face, detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Badge(face: face)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: face.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Text(verbatim: face.title).font(.system(size: 14, weight: .medium)).lineLimit(3).help(face.title)
                if !detail.isEmpty { Text(verbatim: detail).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(3).help(detail) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([face.name, face.title, detail].filter { !$0.isEmpty }.joined(separator: ". "))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

private struct Controls: View {
    let model: BarModel
    private var state: SessionState { model.state }

    var body: some View {
        HStack(spacing: 6) {
            if state.hasTask {
                if !model.isWriting { RoundButton(symbol: "pencil", name: "Correct or add something") { model.write() } }
                // A hand that reaches for Pause has paused it already by moving the mouse. So that the click does not land
                // on Resume, that is a button of its own, and Pause stays where it is and makes the pause a wanted one.
                if case .paused = state.phase {
                    Button("Resume") { model.app.session.send(.resume) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                }
                if state.phase != .review {
                    let isAsked = state.phase == .paused(.asked)
                    RoundButton(symbol: "pause.fill", name: isAsked ? "Paused" : "Pause") { model.app.session.send(.pause) }.disabled(isAsked)
                }
                RoundButton(symbol: "stop.fill", name: "Stop", tint: .red) { model.app.session.send(.stop) }
            } else if case .failed = state.phase {
                Button(model.isSetUp ? "Settings…" : "Set Up…") { model.fix() }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                RoundButton(symbol: "xmark", name: "Dismiss") { model.dismiss() }
            } else {
                RoundButton(symbol: model.wantsVoice ? "keyboard" : "mic", name: model.wantsVoice ? "Type instead (⌘D)" : "Speak instead (⌘D)") { model.switchInput() }
            }
            more
        }
    }

    private var more: some View {
        let chosen = Bindable(model.app.preferences).value
        return Menu {
            Picker("Action Speed", selection: chosen.pace) { ForEach(Preferences.Pace.allCases, id: \.self) { Text(verbatim: $0.name).tag($0) } }
            Picker("Position", selection: chosen.barPlace) {
                Text("Left").tag(Preferences.BarPlace.left)
                Text("Middle").tag(Preferences.BarPlace.center)
                Text("Right").tag(Preferences.BarPlace.right)
            }
            Divider()
            Text(verbatim: "This session: \(Face.money(state.sessionDollars))")
            Button("Forget This Session") { model.app.session.send(.forget) }
            Divider()
            Button("Settings…") { model.app.show(.settings()) }
            Button("Hide the Bar") { model.putAway() }
        } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28).contentShape(.circle) }
            .menuStyle(.button).buttonStyle(RoundStyle()).menuIndicator(.hidden).fixedSize()
            .help("More").accessibilityLabel("More")
    }
}

extension Preferences.Pace {
    var name: String {
        switch self {
        case .deliberate: "Deliberate"
        case .balanced: "Balanced"
        case .fast: "Fast"
        }
    }
}

struct RoundButton: View {
    let symbol: String, name: String
    var tint = Color.primary, size = 28.0
    let act: () -> Void
    var body: some View {
        Button(action: act) { Image(systemName: symbol).font(.system(size: size * 0.43, weight: .semibold)).foregroundStyle(tint).frame(width: size, height: size).contentShape(.circle) }
            .buttonStyle(RoundStyle()).help(name).accessibilityLabel(name)
    }
}

private struct RoundStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(.primary.opacity(configuration.isPressed ? 0.2 : 0.08), in: .circle).opacity(isEnabled ? 1 : 0.4)
    }
}

/// One more part of the bar, below a line.
private struct Part<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        Divider().padding(.horizontal, 14)
        content.padding(.horizontal, 14).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NoticeRow: View {
    let notice: BarModel.Notice, close: () -> Void
    var body: some View {
        Part {
            HStack(spacing: 10) {
                Image(systemName: "info.circle").foregroundStyle(.secondary).accessibilityHidden(true)
                Text(verbatim: notice.text).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true).allowsHitTesting(false)
                Spacer(minLength: 0)
                if let button = notice.button { Button(button.title) { button.act() }.controlSize(.small).fixedSize() }
                RoundButton(symbol: "xmark", name: "Close this note", size: 20, act: close)
            }
        }
    }
}

private struct EndingRow: View {
    let ending: TaskResult, close: () -> Void
    @State private var height = 0.0
    private static let tallest = 220.0

    var body: some View {
        let face = Face(ending)
        Part {
            HStack(alignment: .top, spacing: 12) {
                Badge(face: face, size: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: face.name).font(.system(size: 13, weight: .semibold))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: face.title).font(.system(size: 13))
                            if !face.hint.isEmpty { Text(verbatim: face.hint).font(.system(size: 12)).foregroundStyle(.secondary) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: min(max(height, 16), Self.tallest))
                    if height > Self.tallest { Text("Scroll to read the rest").font(.caption).foregroundStyle(.secondary) }
                }
                if case .completed = ending {
                    RoundButton(symbol: "doc.on.doc", name: "Copy", size: 24) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(face.title, forType: .string)
                    }
                }
                RoundButton(symbol: "xmark", name: "Dismiss", size: 24, act: close)
            }
        }
    }
}

private struct QueueRows: View {
    let queue: [SessionState.Queued]
    /// After a stop or a failure the queue waits for a word.
    let start: (() -> Void)?
    let remove: (SessionState.Queued.ID) -> Void
    private static let most = 4
    var body: some View {
        Part {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(verbatim: "Next").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).allowsHitTesting(false)
                    Spacer(minLength: 0)
                    if let start { Button("Start", action: start).controlSize(.small) }
                }
                ForEach(Array(queue.prefix(Self.most).enumerated()), id: \.element.id) { i, item in
                    let text = Face.clean(item.text)
                    HStack(spacing: 8) {
                        Text(verbatim: "\(i + 1).").font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
                        Text(verbatim: text).font(.system(size: 12)).lineLimit(1).help(text)
                        Spacer(minLength: 0)
                        RoundButton(symbol: "xmark", name: "Remove “\(text)” from the queue", size: 20) { remove(item.id) }
                    }
                }
                if queue.count > Self.most { Text(verbatim: "and \(queue.count - Self.most) more").font(.system(size: 12)).foregroundStyle(.secondary) }
            }
        }
    }
}

/// Who receives the screen now (S-29), what the task has cost, and whether it is being recorded (S-31).
private struct Footer: View {
    let state: SessionState
    static func sending(_ to: String) -> String { "Your screen is being sent to \(ScreenText.clean(to, limit: 40))" }

    var body: some View {
        Part {
            HStack(spacing: 14) {
                if state.hasTask {
                    if let to = state.sendingTo { Label(Self.sending(to), systemImage: "eye.fill").foregroundStyle(.primary) } else { Label("Nothing is being sent", systemImage: "eye.slash") }
                    Spacer(minLength: 0)
                    if state.isRecording { RecordingBadge() }
                    Text(verbatim: "\(state.steps) \(state.steps == 1 ? "step" : "steps")")
                    Text(verbatim: Face.money(state.spent.dollars)).help("What this task has cost so far")
                } else { RecordingBadge() }
            }
            .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).labelStyle(TightLabel())
        }
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 5) { configuration.icon; configuration.title } }
}

private struct RecordingBadge: View {
    var isSmall = false
    var body: some View {
        Label(isSmall ? "Rec" : "Recording", systemImage: "record.circle").labelStyle(TightLabel())
            .font(.system(size: 11, weight: .semibold)).foregroundStyle(.red)
            .padding(.horizontal, 7).padding(.vertical, 2).background(.red.opacity(0.14), in: .capsule).fixedSize()
            .help("Pictures and prompts are being written to this Mac's disk, for finding bugs. Turn it off in Settings.")
            .accessibilityLabel("Recording for debugging")
    }
}
