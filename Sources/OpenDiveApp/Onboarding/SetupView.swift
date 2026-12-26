import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import SwiftUI

extension SetupStep {
    var title: String {
        switch self {
        case .consent: "Your consent"
        case .model: "Model"
        case .control: "Use your apps"
        case .screen: "See your screen"
        case .picture: "First picture"
        case .task: "First task"
        }
    }
    var symbol: String {
        switch self {
        case .consent: "hand.raised"
        case .model: "key"
        case .control: "cursorarrow.click"
        case .screen: "rectangle.dashed.badge.record"
        case .picture: "camera"
        case .task: "sparkles"
        }
    }
}

/// One window: the steps on the left with where each stands, the one to do now on the right.
struct SetupView: View {
    static let size = CGSize(width: 720, height: 480)
    let model: SetupModel
    let close: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            steps.frame(width: 190).frame(maxHeight: .infinity, alignment: .top).background(.quaternary.opacity(0.4))
            Divider()
            Group {
                switch model.step {
                case .consent: ConsentStep(model: model, close: close)
                case .model: ModelStep(model: model)
                case .control: PermissionStep(model: model, pane: .control)
                case .screen: PermissionStep(model: model, pane: .screen)
                case .picture: PictureStep(model: model)
                case .task: TaskStep(model: model, close: close)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        // Nobody has to press Continue after good news.
        .onChange(of: model.desk.standing) { if model.step == .model, model.desk.isReady { model.advance() } }
        // Only while somebody looks at a permission step.
        .task(id: model.step) {
            guard model.step == .control || model.step == .screen else { return }
            for await _ in model.access.changes() { model.refresh() }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SetupStep.allCases) { step in
                let isDone = model.isDone(step), isReachable = model.isReachable(step)
                Button { model.step = step } label: {
                    HStack(spacing: 8) {
                        Image(systemName: isDone ? "checkmark.circle.fill" : step.symbol).foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary)).frame(width: 20)
                        Text(step.title).fontWeight(step == model.step ? .semibold : .regular)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7).contentShape(Rectangle())
                    .background(step == model.step ? AnyShapeStyle(.selection.opacity(0.35)) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain).disabled(!isReachable)
                .accessibilityLabel("Step \(step.rawValue + 1) of \(SetupStep.allCases.count), \(step.title)")
                .accessibilityValue(isDone ? "done" : step == model.step ? "now" : "to do")
                .accessibilityAddTraits(step == model.step ? .isSelected : [])
            }
            Spacer()
            Text("Microphone: not needed now. It comes with voice, and then asks first.").font(.caption).foregroundStyle(.secondary).padding(10)
        }
        .padding(.horizontal, 10).padding(.top, 14)
    }
}

/// Title, text and what to press, at the same place in every step.
private struct StepPage<Content: View, Actions: View>: View {
    let title: String
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    content
                }
                .padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 16).frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            Divider()
            HStack(spacing: 10) { Spacer(); actions }.padding(.horizontal, 20).padding(.vertical, 14).controlSize(.large)
        }
    }
}

private struct Bullets: View {
    let title: String, symbol: String, color: Color, lines: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.headline)
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: symbol).font(.caption.bold()).foregroundStyle(color).accessibilityHidden(true)
                    Text(line).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ConsentStep: View {
    let model: SetupModel
    let close: () -> Void

    var body: some View {
        let desk = model.desk
        StepPage(title: "\(Brand.name) sees your screen, and sends it to a model") {
            VStack(alignment: .leading, spacing: 6) {
                ProviderPicker(desk: desk, title: "Send it to").fixedSize()
                Text(desk.isOnThisMac ? "Your screen goes to \(desk.facts.place). Nothing leaves this Mac." : "Your screen goes to \(desk.facts.place).")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let warning = desk.warning { WarningBox(warning) }
            HStack(alignment: .top, spacing: 20) {
                Bullets(title: "Sent while a task runs", symbol: "arrow.up", color: .accentColor, lines: ["Pictures of your screen", "The text of the window in front", "What you ask for"]).frame(maxWidth: .infinity, alignment: .leading)
                Bullets(title: "Never sent", symbol: "xmark", color: .secondary, lines: ["What is in password fields", "Password managers, and the apps and sites you exclude", "Private browsing windows of the usual browsers", "Sound. Voice comes later and asks first"]).frame(maxWidth: .infinity, alignment: .leading)
            }
            DisclosureGroup("What \(desk.receiver.name) does with it") { VStack(alignment: .leading, spacing: 8) { FactsView(facts: desk.facts) }.padding(.top, 6) }
        } actions: {
            if desk.hasConsent {
                Text("You agreed to \(desk.receiver.name).").font(.callout).foregroundStyle(.secondary)
                Button("Continue") { model.advance() }.keyboardShortcut(.defaultAction)
            } else {
                Button("Not Now", action: close)
                Button("Agree and Continue") { model.agree() }.keyboardShortcut(.defaultAction)
                    .accessibilityHint("Allows \(Brand.name) to send your screen to \(desk.receiver.name) while a task runs")
            }
        }
    }
}

private struct ModelStep: View {
    let model: SetupModel

    var body: some View {
        let desk = model.desk
        StepPage(title: desk.provider.isLocal ? "Which model on this Mac?" : "Your key for \(desk.provider.name)") {
            if !desk.provider.isLocal {
                Text("The key goes into your Keychain and is never shown again. \(desk.provider.name) charges you for what you use.").fixedSize(horizontal: false, vertical: true)
                if !desk.hasKey, let page = desk.provider.keyPage { Link("Get a key from \(desk.provider.name)", destination: page) }
            } else {
                Text("\(desk.provider.name) has to be running, with a model that can see pictures.").fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 12) {
                KeyRow(desk: desk, takesFocus: true) { desk.test() }
                ModelPicker(desk: desk)
            }
            // The model chosen here can belong to the cloud of a program on this Mac, which nobody has agreed to yet.
            if !desk.hasConsent { AgreeRow(desk: desk) }
            if desk.hasKey { KeyTest(desk: desk) }
        } actions: {
            Button("Continue") { model.advance() }.keyboardShortcut(.defaultAction).disabled(!model.isDone(.model))
        }
    }
}

private struct PermissionStep: View {
    let model: SetupModel, pane: Permissions.Pane

    var body: some View {
        let info = MacPrivacy.pane(pane == .control ? MacPrivacy.control : MacPrivacy.screen, on: model.access.version)
        let isDone = model.isDone(pane == .control ? .control : .screen), wasAsked = model.asked.contains(pane)
        StepPage(title: pane == .control ? "Let \(Brand.name) use your apps" : "Let \(Brand.name) see your screen") {
            Text(pane == .control ? "To click and type for you, \(Brand.name) needs a switch in System Settings." : "To know what to click, \(Brand.name) needs one more switch in System Settings. It looks only while a task runs.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(Array(info.steps.enumerated()), id: \.offset) { i, text in
                    HStack(alignment: .firstTextBaseline, spacing: 9) {
                        Text("\(i + 1)").font(.callout.bold().monospacedDigit()).foregroundStyle(.secondary).frame(width: 14, alignment: .trailing)
                        Text(text).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Text("It is under Privacy & Security, \(info.name).").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let note = info.note { Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            if isDone {
                if pane == .control, model.control == .scoped { Notice("Allowed for the apps you chose.", .good) }
                else if pane == .control, model.control == .unknown { Notice("Allowed, but macOS only half says so. Reopening \(Brand.name) settles it.", .caution) }
                else { Notice("Allowed.", .good) }
            } else if wasAsked {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for the switch. This goes on by itself.").font(.callout).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                if pane == .screen { Text("Switched it on and nothing happens? Then \(Brand.name) has to reopen to notice.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
        } actions: {
            if isDone {
                if model.control == .unknown, pane == .control { Button("Reopen") { model.access.relaunch() } }
                Button("Continue") { model.advance() }.keyboardShortcut(.defaultAction)
            } else if wasAsked {
                if pane == .screen { Button("Reopen \(Brand.name)") { model.access.relaunch() } }
                Button("Open System Settings") { model.access.open(pane) }.keyboardShortcut(.defaultAction)
            } else {
                Button("Allow…") { model.ask(for: pane) }.keyboardShortcut(.defaultAction).accessibilityHint("macOS asks, and then System Settings opens")
            }
        }
    }
}

private struct PictureStep: View {
    let model: SetupModel

    var body: some View {
        StepPage(title: "One picture, to get a question out of the way") {
            Text("macOS asks once more when an app takes its first picture. It says that \(Brand.name) “is requesting to bypass the system private window picker”.").fixedSize(horizontal: false, vertical: true)
            Text("Click **Allow** in that box. Otherwise it would come in the middle of a task.").fixedSize(horizontal: false, vertical: true)
            Text("The picture is too small to read. It is thrown away and not sent. macOS may ask again from time to time.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            switch model.picture {
            case .none: if model.isDone(.picture) { Notice("Done.", .good) }
            case .waiting: HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Waiting for your answer in the box of macOS…").font(.callout).foregroundStyle(.secondary) }.accessibilityElement(children: .combine)
            case .refused(let why): Notice(why, .warning)
            }
        } actions: {
            if model.isDone(.picture) { Button("Continue") { model.advance() }.keyboardShortcut(.defaultAction) }
            else { Button("Take the Picture") { model.takePicture() }.keyboardShortcut(.defaultAction).disabled(model.picture == .waiting) }
        }
    }
}

private struct TaskStep: View {
    let model: SetupModel
    let close: () -> Void
    @State private var text = ""
    /// Quick, harmless, and with apps every Mac has.
    static let examples = ["Open Calculator and work out 18% of 249", "Write “Hello from \(Brand.name)” in a new note", "Open Safari and look up tonight's weather"]

    var body: some View {
        StepPage(title: title) {
            switch model.trial {
            case .running(let task):
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(model.app.session.state.label.isEmpty ? task : model.app.session.state.label).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Text("Move the mouse whenever you want it back. Press Esc twice to stop.").font(.callout).foregroundStyle(.secondary)
            case .ended(.completed(let words)):
                Notice(words.isEmpty ? "It is done." : words, .good)
                Text("From now on, press \(ShortcutCheck.text(model.app.preferences.value.shortcut)) in any app and say what you need. What it may do and see is in Settings.").fixedSize(horizontal: false, vertical: true)
            default:
                if let trouble { Notice(trouble, .warning) }
                Text("Pick one, or write your own. \(Brand.name) works with your mouse and keyboard, so let go of them for a moment. Move the mouse to take over.").fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Self.examples, id: \.self) { example in
                        Button { model.start(example) } label: {
                            HStack { Text(example); Spacer(); Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true) }.padding(.vertical, 4).contentShape(Rectangle())
                        }
                        .accessibilityHint("Starts this task")
                    }
                }
                .buttonStyle(.bordered).controlSize(.large)
                TextField("Your own task", text: $text, prompt: Text("Or something of your own")).textFieldStyle(.roundedBorder).onSubmit { model.start(text) }
            }
        } actions: {
            switch model.trial {
            case .running: Button("Stop") { model.app.session.send(.stop) }
            case .ended(.completed): Button("Done", action: close).keyboardShortcut(.defaultAction)
            default:
                Button(model.isFinished ? "Close" : "Skip") { model.finish(); close() }
                Button("Start") { model.start(text) }.keyboardShortcut(.defaultAction).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var title: String {
        switch model.trial { case .running: "Working on it"; case .ended(.completed): "That was your first task"; default: "Try it" }
    }

    private var trouble: String? {
        switch model.trial {
        case .failed(let why), .ended(.failed(let why)): why
        case .ended(.stopped): "Stopped. Nothing more happens."
        case .ended(.stalled(let why)): "It got stuck: \(why.trimmingCharacters(in: ["."]))."
        case .ended(.limitReached(let what)): "It reached the \(what)."
        default: nil
        }
    }
}
