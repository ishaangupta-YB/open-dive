import OpenDiveCore
import OpenDiveMac
import OpenDiveSession
import SwiftUI

struct BarView: View {
    let model: BarModel
    static let width = 480.0
    private var state: SessionState { model.state }

    var body: some View {
        let isSmall = model.shown == .small || model.shown == .hidden && model.form == .small
        // What opens anew is there as it is, and does not turn from something nobody saw.
        let moves = !isStill && model.panel?.isThere ?? false
        // The sheet fills the window, which grows and shrinks to the size of what is on it. While one turns into the other both are
        // there, and only the one to come counts.
        ZStack(alignment: .top) {
            if isSmall {
                SignView(model: model).fixedSize().onGeometryChange(for: CGSize.self) { $0.size } action: { if model.form == .small { model.resized($0) } }
                    .transition(.scale(scale: 0.7, anchor: .top).combined(with: .opacity))
            } else {
                // macOS puts the ring on some button of a window that nobody is typing in.
                full.focusEffectDisabled(!model.hasKeyboard).fixedSize().onGeometryChange(for: CGSize.self) { $0.size } action: { if model.form != .small { model.resized($0) } }
                    .transition(.scale(scale: 0.9, anchor: .top).combined(with: .opacity))
            }
        }
        .animation(moves ? Look.soft : nil, value: isSmall)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .top)
        .background { DragArea(onDrop: { model.app.preferences.value.barPlace = model.dropped() }, onClick: { if isSmall { model.open() } }) }
        .onSheet(isSmall ? 24 : Theme.Radius.extraLarge)
        .animation(moves ? Look.soft : nil, value: isSmall)
        .tint(.theme(.primary))
    }
    @Environment(\.accessibilityReduceMotion) private var isStill

    // MARK: Forms

    private var full: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if state.phase == .idle {
                    Badge(face: Face(state)).accessibilityHidden(false).accessibilityLabel(Face(state).name).allowsHitTesting(false)
                    RequestField(model: model, placeholder: "What should I do?")
                } else if state.phase == .listening { HearingStatus(hearing: state.hearing, understood: state.understanding) } else { Status(face: face, detail: detail, steps: state.steps) }
                Controls(model: model)
            }
            .padding(.leading, 14).padding(.trailing, 12).padding(.vertical, 13)
            if state.phase != .idle, model.showsField { field }
            if state.input == .voice, state.hearing == nil, state.understanding == nil { Late { GettingReadyRow { model.switchInput() } } }
            if state.hasTask, state.hearing != nil || state.understanding != nil { HearingRow(hearing: state.hearing, understood: state.understanding) { model.switchInput() } }
            if let problem = state.voiceProblem, model.notice == nil {
                NoticeRow(notice: .init(text: problem.text, button: problem.remedy.map { ($0, { @MainActor in Permissions.open(problem) }) })) { model.app.session.send(.dismiss) }
            }
            if let notice = model.notice, model.showsField { NoticeRow(notice: notice) { notice.refused(); model.notice = nil } }
            if state.phase == .idle ? state.ending != nil : state.hasTask && state.phase != .review && !state.reply.answer.isEmpty { EndingRow(state: state, steps: model.steps) { model.dismiss() } }
            if !state.queue.isEmpty { QueueRows(queue: state.queue, start: state.hasTask ? nil : { model.app.session.send(.resume) }) { model.app.session.send(.dequeue($0)) } }
            if state.hasTask || state.isRecording { Footer(state: state, isUnasked: model.app.preferences.value.neverAsks) }
        }
        .frame(width: Self.width)
    }

    /// Without a permission everything else that is said about a failure misses the point.
    private var face: Face {
        var face = Face(state, activity: model.app.session.activity)
        if case .failed = state.phase, model.lacksPermission { face.title = "macOS does not let \(Brand.name) use your apps yet. The setup shows which switch is missing." }
        return face
    }

    /// What it was asked, while it works. What it remarks on the way changes too often to be read here, and stands with the steps.
    private var detail: String {
        let face = face
        switch state.phase {
        case .working: break
        // The button beside it says how to go on.
        case .paused(.takeover), .paused(.asked): return face.title
        case .review: return state.hearing == nil ? face.hint : "Press a button. A spoken yes does not count"
        default: return [face.title, face.hint].filter { !$0.isEmpty }.joined(separator: ". ")
        }
        return state.instruction.map { "“\(Face.clean($0))”" } ?? ""
    }

    private var field: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                RequestField(model: model, placeholder: state.hasTask ? "Correct it, or add something" : "What should I do?")
                if model.hasWords { SendButton(model: model, size: 22) }
            }
            .padding(.leading, 11).padding(.trailing, 7).padding(.vertical, 7)
            .onField(isFocused: model.hasKeyboard)
            if state.hasTask { HStack(spacing: 14) { KeyHint(key: "↩", does: "Tell it now"); KeyHint(key: "⌘ ↩", does: "Do it afterwards") }.padding(.leading, 4).padding(.top, 2) }
        }
        .padding(.horizontal, 14).padding(.bottom, 12)
    }
}

/// The state in words beside its sign.
private struct Status: View {
    let face: Face, detail: String, steps: Int
    /// Nothing has changed for a while. A free model may be asked again for up to a minute, and silence looks like a crash.
    @State private var isSlow = false
    private struct Moment: Hashable { var face: String, detail: String, steps: Int }
    var body: some View {
        // At work what it does says more than that it works, and the ring turns. Every other state has a name.
        let title = face.outline == .ring ? face.title : face.name, detail = isSlow ? "This takes longer than usual" : detail
        HStack(spacing: 12) {
            Badge(face: face)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.strong).lineLimit(3).help(title)
                if !detail.isEmpty { Text(verbatim: detail).font(.second).lineSpacing(1).foregroundStyle(.theme(.mutedForeground)).lineLimit(3).help(detail) }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .task(id: Moment(face: face.spoken, detail: self.detail, steps: steps)) {
            isSlow = false
            guard face.outline == .ring, (try? await Task.sleep(for: .seconds(8))) != nil else { return }
            isSlow = true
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
                    Button("Resume") { model.app.session.send(.resume) }.buttonStyle(WordStyle(isMain: true)).fixedSize()
                }
                if state.phase != .review {
                    if state.phase != .paused(.asked) { RoundButton(symbol: "pause.fill", name: "Pause") { model.app.session.send(.pause) } }
                }
                RoundButton(symbol: "stop.fill", name: "Stop", ink: .theme(.failed)) { model.app.session.send(.stop) }
            } else if case .failed = state.phase {
                Button(model.isSetUp ? "Settings…" : "Set Up…") { model.fix() }.buttonStyle(WordStyle(isMain: true)).fixedSize()
                RoundButton(symbol: "xmark", name: "Dismiss") { model.dismiss() }
            } else if state.phase == .listening {
                if let hearing = state.hearing, !hearing.text.isEmpty, hearing.mode != .held { RoundButton(symbol: "arrow.up", name: "Do it now", isMain: true) { model.app.session.send(.finishSpeaking) } }
                RoundButton(symbol: "keyboard", name: "Type instead (⌘D)") { model.switchInput() }
            } else {
                if state.phase == .idle, model.hasWords { SendButton(model: model) }
                RoundButton(symbol: "mic.fill", name: model.app.preferences.value.voiceConsent == nil ? "Speak instead (⌘D)" : "Speak instead (⌘D), or hold \(model.app.preferences.value.talkKeyName)") { model.switchInput() }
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
            Picker("Approvals", selection: Binding(get: { chosen.wrappedValue.approvals }, set: { mode in
                // That one takes a second look, and Touch ID.
                if mode == .never { model.app.show(.settings(.control)) } else { chosen.wrappedValue.approvals = mode }
            })) { ForEach(Preferences.Approvals.allCases, id: \.self) { Text(verbatim: $0.name).tag($0) } }
            Divider()
            Text(verbatim: "This session: \(Face.money(state.sessionDollars))")
            Button("Forget This Session") { model.app.session.send(.forget) }
            Divider()
            Button("Settings…") { model.app.show(.settings()) }
            Button("Hide the Bar") { model.putAway() }
        } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28).contentShape(.rect) }
            .menuStyle(.button).buttonStyle(SignStyle()).menuIndicator(.hidden).fixedSize()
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

/// What Return does, for the mouse. Only there when there is something to send.
private struct SendButton: View {
    let model: BarModel
    var size = 28.0
    var body: some View {
        RoundButton(symbol: "arrow.up", name: "Send (↩)", size: size, isMain: true) { model.send() }.transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}

/// One more part of the bar, below a line.
private struct Part<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        Line().padding(.horizontal, 14)
        content.padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct NoticeRow: View {
    let notice: BarModel.Notice, close: () -> Void
    var body: some View {
        Part {
            HStack(spacing: 10) {
                Image(systemName: "info.circle").foregroundStyle(.theme(.mutedForeground)).accessibilityHidden(true)
                Text(verbatim: notice.text).font(.second).lineSpacing(1).fixedSize(horizontal: false, vertical: true).allowsHitTesting(false)
                Spacer(minLength: 0)
                if let button = notice.button { Button(button.title) { button.act() }.buttonStyle(WordStyle(height: 24)).fixedSize() }
                RoundButton(symbol: "xmark", name: "Close this note", size: 20, act: close)
            }
        }
    }
}

/// The answer while it arrives and afterwards, in the same place, and on request the steps that led to it.
private struct EndingRow: View {
    let state: SessionState, steps: [ActionRecord], close: () -> Void
    @State private var showsSteps = false
    private static let tallest = 340.0, tallestSteps = 160.0

    var body: some View {
        let face = state.ending.map(Face.init), answer = state.reply.answer, remarks = state.reply.remarks
        Part {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Badge(face: face ?? Face(state), size: 26)
                    Text(verbatim: face?.name ?? "Answer").font(.strong)
                    Spacer(minLength: 0)
                    if !answer.isEmpty { CopyButton(text: answer) }
                    if state.ending != nil { RoundButton(symbol: "xmark", name: "Dismiss", size: 24, act: close) }
                }
                .frame(height: 26)
                if !answer.isEmpty { AnswerScroll(tallest: Self.tallest) { AnswerView(answer, isOpen: !state.reply.isComplete).textSelection(.enabled) } }
                if let face, answer.isEmpty || !isGood {
                    VStack(alignment: .leading, spacing: 4) {
                        if !face.title.isEmpty { Text(verbatim: face.title).font(.result).lineSpacing(3) }
                        if !face.hint.isEmpty { Text(verbatim: face.hint).font(.second).foregroundStyle(.theme(.mutedForeground)) }
                        // Why the stronger model could not help, for instance.
                        if !isGood, let notice = state.reply.notice { Text(verbatim: notice).font(.second).foregroundStyle(.theme(.mutedForeground)) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                if face != nil, !steps.isEmpty || !remarks.isEmpty {
                    Line()
                    Button { showsSteps.toggle() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: showsSteps ? "chevron.down" : "chevron.right").font(.system(size: 10, weight: .semibold)).frame(width: 10)
                            Text(verbatim: steps.isEmpty ? "What it said on the way" : "\(steps.count) \(steps.count == 1 ? "step" : "steps")").font(.second)
                        }
                        .foregroundStyle(.theme(.mutedForeground)).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityHint(showsSteps ? "Hides them" : "Shows them")
                    if showsSteps {
                        AnswerScroll(tallest: Self.tallestSteps) {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(steps) { StepRow(step: $0) }
                                if !remarks.isEmpty {
                                    if !steps.isEmpty { Text(verbatim: "What it said on the way").font(.small).foregroundStyle(.theme(.mutedForeground)).padding(.top, 6) }
                                    ForEach(Array(remarks.enumerated()), id: \.offset) { Text(verbatim: $1).font(.second).fixedSize(horizontal: false, vertical: true) }
                                }
                            }
                        }
                        .accessibilityElement(children: .contain).accessibilityLabel("What was done")
                    }
                }
            }
        }
    }
    private var isGood: Bool { if case .completed? = state.ending { true } else { false } }
}

private struct StepRow: View {
    let step: ActionRecord
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: step.step).font(.step).lineLimit(1).truncationMode(.middle).help(step.step)
            Spacer(minLength: 0)
            // Whatever did not simply work has to be seen.
            Text(verbatim: step.outcome == "Done" ? step.app : step.outcome).font(.second).foregroundStyle(.theme(.mutedForeground)).lineLimit(1).truncationMode(.tail).frame(maxWidth: 170, alignment: .trailing).help(step.outcome)
        }
        .accessibilityElement(children: .combine)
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
                    Text(verbatim: "Up next").font(.small).foregroundStyle(.theme(.mutedForeground)).allowsHitTesting(false)
                    Spacer(minLength: 0)
                    if let start { Button("Start", action: start).buttonStyle(WordStyle(height: 24)) }
                }
                ForEach(Array(queue.prefix(Self.most).enumerated()), id: \.element.id) { i, item in
                    let text = Face.clean(item.text)
                    HStack(spacing: 8) {
                        Text(verbatim: "\(i + 1).").font(.second.monospacedDigit()).foregroundStyle(.theme(.mutedForeground))
                        Text(verbatim: text).font(.second).lineLimit(1).help(text)
                        Spacer(minLength: 0)
                        RoundButton(symbol: "xmark", name: "Remove “\(text)” from the queue", size: 20) { remove(item.id) }
                    }
                }
                if queue.count > Self.most { Text(verbatim: "and \(queue.count - Self.most) more").font(.second).foregroundStyle(.theme(.mutedForeground)) }
            }
        }
    }
}

/// Who receives the screen now (S-29), what the task has cost, and whether it is being recorded (S-31).
private struct Footer: View {
    let state: SessionState, isUnasked: Bool
    static func sending(_ to: String) -> String { "Your screen goes to \(ScreenText.clean(to, limit: 40))" }

    var body: some View {
        HStack(spacing: 5) {
            if state.hasTask {
                if let to = state.sendingTo { Label(Self.sending(to), systemImage: "eye.fill").foregroundStyle(.theme(.popoverForeground)) } else { Label("Nothing is being sent", systemImage: "eye.slash") }
                Spacer(minLength: 8)
                if isUnasked { UnaskedBadge().padding(.trailing, 5) }
                if state.isRecording { RecordingBadge().padding(.trailing, 5) }
                Text(verbatim: "\(state.steps) \(state.steps == 1 ? "step" : "steps")")
                Text(verbatim: "·").accessibilityHidden(true)
                Text(verbatim: Face.money(state.spent.dollars)).help("What this task has cost so far")
            } else { RecordingBadge() }
        }
        .font(.small).foregroundStyle(.theme(.mutedForeground)).lineLimit(1).labelStyle(TightLabel())
        .padding(.horizontal, 16).padding(.top, 1).padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 5) { configuration.icon; configuration.title } }
}

/// They chose never to be asked, and should not forget it while something runs.
private struct UnaskedBadge: View {
    var isSmall = false
    var body: some View {
        HStack(spacing: 5) { Image(systemName: "hand.raised.slash.fill"); if !isSmall { Text("Not asking") } }
            .font(.small).foregroundStyle(.theme(.pausedInk))
            .padding(.horizontal, isSmall ? 5 : 7).padding(.vertical, 2).background(.theme(.paused), in: .rect(cornerRadius: Theme.Radius.small)).fixedSize()
            .help("Risky steps happen without a question. Change it in Settings.")
            .accessibilityElement(children: .ignore).accessibilityLabel("Not asking before risky steps")
    }
}

private struct RecordingBadge: View {
    var isSmall = false
    var body: some View {
        Label(isSmall ? "Rec" : "Recording", systemImage: "record.circle").labelStyle(TightLabel())
            .font(.small).foregroundStyle(.theme(.failedInk))
            .padding(.horizontal, 7).padding(.vertical, 2).background(.theme(.failed), in: .rect(cornerRadius: Theme.Radius.small)).fixedSize()
            .help("Pictures and prompts are being written to this Mac's disk, for finding bugs. Turn it off in Settings.")
            .accessibilityLabel("Recording for debugging")
    }
}
