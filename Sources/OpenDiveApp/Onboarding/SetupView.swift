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
        case .consent: "hand.raised.fill"
        case .model: "key"
        case .control: "cursorarrow.click.2"
        case .screen: "eye"
        case .picture: "camera"
        case .task: "sparkles"
        }
    }
}

/// One thing at a time: where we are at the top, what it is about in the middle, what to press below.
struct SetupView: View {
    static let size = CGSize(width: 620, height: 632)
    let model: SetupModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Steps(model: model).padding(.top, 20)
            Group {
                switch model.step {
                case .consent: ConsentStep(model: model, close: close)
                case .model: ModelStep(model: model, close: close)
                case .control: PermissionStep(model: model, pane: .control)
                case .screen: PermissionStep(model: model, pane: .screen)
                case .picture: PictureStep(model: model)
                case .task: TaskStep(model: model, close: close)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(model.step)
            .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.18), value: model.step)
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(.pane(.ink)).background(.pane(.ground)).tint(.pane(.control)).labeledContentStyle(Spread())
        .ignoresSafeArea()
        // Nobody has to press Continue after good news.
        .onChange(of: model.desk.standing) { if model.step == .model, model.desk.isReady { model.advance() } }
        // Only while somebody looks at a permission step.
        .task(id: model.step) {
            guard model.step == .control || model.step == .screen else { return }
            for await _ in model.access.changes() { model.refresh() }
        }
    }
}

/// How far it is. Every piece leads to its step, once that can be done.
private struct Steps: View {
    let model: SetupModel
    @Environment(\.accessibilityReduceMotion) private var isStill
    var body: some View {
        HStack(spacing: 5) {
            ForEach(SetupStep.allCases) { step in
                let isDone = model.isDone(step), isNow = step == model.step
                Button { model.step = step } label: {
                    Capsule().fill(.pane(isNow || isDone ? .control : .line))
                        .frame(width: isNow ? 34 : 18, height: 4).padding(.vertical, 8).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(!model.isReachable(step)).help(step.title)
                .accessibilityLabel("Step \(step.rawValue + 1) of \(SetupStep.allCases.count), \(step.title)")
                .accessibilityValue(isDone ? "done" : isNow ? "now" : "to do")
                .accessibilityAddTraits(isNow ? .isSelected : [])
            }
        }
        .animation(isStill ? nil : Look.change, value: model.step)
    }
}

/// The sign, the title, one sentence, and what to press, at the same place in every step.
private struct StepPage<Content: View, Actions: View>: View {
    let step: SetupStep, title: String, lead: String
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 9) {
                        sign.padding(.bottom, 5)
                        Text(title).font(.title).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                        Text(lead).font(.words).foregroundStyle(.pane(.second)).multilineTextAlignment(.center).lineSpacing(2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 430)
                    }
                    content
                }
                .padding(.horizontal, 48).padding(.top, 18).padding(.bottom, 16).frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            HStack(spacing: 10) { actions }.controlSize(.large).padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 24)
        }
    }

    @ViewBuilder private var sign: some View {
        if step == .consent { AppMark(size: 64) } else {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.pane(.group)).frame(width: 64, height: 64)
                .overlay { Image(systemName: step.symbol).font(.system(size: 26, weight: .medium)).foregroundStyle(.pane(.link)) }
                .accessibilityHidden(true)
        }
    }
}

/// What belongs together, on ground of its own.
private struct Card<Content: View>: View {
    var spacing = 10.0
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .onPane()
    }
}

private struct Bullets: View {
    let title: String, symbol: String, color: Color, lines: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.strong)
            ForEach(lines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: symbol).font(.small).foregroundStyle(color).accessibilityHidden(true)
                    Text(line).font(.second).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The switch as it looks in System Settings, so that nobody has to search for it.
private struct SwitchPicture: View {
    let pane: String, isOn: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Text("System Settings"); Image(systemName: "chevron.right").imageScale(.small); Text("Privacy & Security"); Image(systemName: "chevron.right").imageScale(.small); Text(pane)
            }
            .font(.small).foregroundStyle(.pane(.second)).lineLimit(1)
            HStack(spacing: 10) {
                AppMark(size: 26)
                Text(Brand.name).font(.words)
                Spacer()
                Toggle("", isOn: .constant(isOn)).toggleStyle(.switch).labelsHidden().allowsHitTesting(false)
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("In System Settings, Privacy & Security, \(pane), the switch beside \(Brand.name)").accessibilityValue(isOn ? "on" : "off")
    }
}

private struct ConsentStep: View {
    let model: SetupModel
    let close: () -> Void

    var body: some View {
        let desk = model.desk
        StepPage(step: .consent, title: "\(Brand.name) sees your screen, and sends it to a model",
                 lead: desk.isOnThisMac ? "Your screen goes to \(desk.facts.place). Nothing leaves this Mac." : "That is how it knows where to click. Your screen goes to \(desk.facts.place).") {
            Card {
                ProviderPicker(desk: desk, title: "Send it to")
                if let warning = desk.warning { WarningBox(warning) }
            }
            Card(spacing: 12) {
                HStack(alignment: .top, spacing: 18) {
                    Bullets(title: "Sent while a task runs", symbol: "arrow.up.circle.fill", color: .pane(.link), lines: ["Pictures of your screen", "The text of the window in front", "What you ask for"])
                    Bullets(title: "Never sent", symbol: "lock.fill", color: .pane(.link), lines: ["What is in password fields", "Password managers, and the apps and sites you exclude", "Private browsing windows of the usual browsers", "Sound. If you turn voice on, this Mac turns it into text"])
                }
                Divider()
                DisclosureGroup("What \(desk.receiver.name) does with it") { VStack(alignment: .leading, spacing: 8) { FactsView(facts: desk.facts) }.padding(.top, 6) }.font(.second)
            }
        } actions: {
            if desk.hasConsent {
                Text("You agreed to \(desk.receiver.name).").font(.second).foregroundStyle(.pane(.second))
                Spacer()
                Button(model.missing.isEmpty ? "Done" : "Continue") { model.continueSetup(close: close) }.isMain()
            } else {
                Button("Not Now", action: close)
                Spacer()
                Button("Agree and Continue") { model.agree() }.isMain()
                    .accessibilityHint("Allows \(Brand.name) to send your screen to \(desk.receiver.name) while a task runs")
            }
        }
    }
}

private struct ModelStep: View {
    let model: SetupModel
    let close: () -> Void

    var body: some View {
        let desk = model.desk
        StepPage(step: .model, title: desk.provider.isPlan ? "Your ChatGPT plan" : desk.provider.isLocal ? "Which model on this Mac?" : "Your key for \(desk.provider.name)",
                 lead: desk.provider.isPlan ? "Tasks count toward the limits of your plan. Nothing is charged to a key." : desk.provider.isLocal ? "\(desk.provider.name) has to be running, with a model that can see pictures." : "It goes into your Keychain and is never shown again. \(desk.provider.name) charges you for what you use.") {
            Card(spacing: 12) {
                KeyRow(desk: desk, takesFocus: true) { desk.test() }
                if !desk.provider.isLocal, !desk.hasKey, let page = desk.provider.keyPage { Link("Get a key from \(desk.provider.name) ↗", destination: page).asLink().font(.second).accessibilityLabel("Get a key from \(desk.provider.name)") }
                Divider()
                ModelPicker(desk: desk)
            }
            // The model chosen here can belong to the cloud of a program on this Mac, which nobody has agreed to yet.
            if !desk.hasConsent { Card { AgreeRow(desk: desk) } }
            if desk.hasKey { Card { KeyTest(desk: desk) } }
        } actions: {
            Spacer()
            Button(model.missing.isEmpty ? "Done" : "Continue") { model.continueSetup(close: close) }.isMain().disabled(!model.isDone(.model))
        }
    }
}

private struct PermissionStep: View {
    let model: SetupModel, pane: Permissions.Pane

    var body: some View {
        let info = MacPrivacy.pane(pane == .control ? MacPrivacy.control : MacPrivacy.screen, on: model.access.version)
        let isDone = model.isDone(pane == .control ? .control : .screen), wasAsked = model.asked.contains(pane)
        StepPage(step: pane == .control ? .control : .screen, title: pane == .control ? "Let \(Brand.name) use your apps" : "Let \(Brand.name) see your screen",
                 lead: pane == .control ? "To click and type for you, it needs a switch in System Settings." : "To know what to click, it needs one more switch. It looks only while a task runs.") {
            Card { SwitchPicture(pane: info.name, isOn: isDone) }
            Card(spacing: 9) {
                ForEach(Array(info.steps.enumerated()), id: \.offset) { i, text in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(i + 1)").font(.system(size: 11, weight: .bold).monospacedDigit()).foregroundStyle(.pane(.link)).frame(width: 20, height: 20).background(.pane(.group), in: .circle)
                        Text(text).font(.words).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let note = info.note { Text(note).font(.second).foregroundStyle(.pane(.second)).fixedSize(horizontal: false, vertical: true) }
            }
            if isDone {
                if pane == .control, model.control == .scoped { Notice("Allowed for the apps you chose.", .good) }
                else if pane == .control, model.control == .unknown { Notice("Allowed, but macOS only half says so. Reopening \(Brand.name) settles it.", .caution) }
                else { Notice("Allowed.", .good) }
            } else if wasAsked {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for the switch. This goes on by itself.").font(.second).foregroundStyle(.pane(.second))
                }
                .accessibilityElement(children: .combine)
                Text(pane == .screen ? "Switched it on and nothing happens? Then \(Brand.name) has to reopen to notice." :
                     "Is it on already? Then that switch belongs to an older copy. Select \(Brand.name) in the list, press the minus below it, and quit and open \(Brand.name) again.")
                    .font(.second).foregroundStyle(.pane(.second)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        } actions: {
            if isDone {
                if model.control == .unknown, pane == .control { Button("Reopen") { model.access.relaunch() } }
                Spacer()
                Button("Continue") { model.advance() }.isMain()
            } else if wasAsked {
                if pane == .screen { Button("Reopen \(Brand.name)") { model.access.relaunch() } }
                Spacer()
                Button("Open System Settings") { model.access.open(pane) }.isMain()
            } else {
                Spacer()
                Button("Allow…") { model.ask(for: pane) }.isMain().accessibilityHint("macOS asks, and then System Settings opens")
            }
        }
    }
}

private struct PictureStep: View {
    let model: SetupModel

    var body: some View {
        StepPage(step: .picture, title: "One picture, to get a question out of the way", lead: "macOS asks once more when an app takes its first picture. Better now than in the middle of a task.") {
            Card {
                HStack(alignment: .top, spacing: 12) {
                    AppMark(size: 36)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("“\(Brand.name)” is requesting to bypass the system private window picker").font(.strong).fixedSize(horizontal: false, vertical: true)
                        Text("Click **Allow** in that box.").font(.words).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Text("The picture is too small to read. It is thrown away and not sent. macOS may ask again from time to time.").font(.second).foregroundStyle(.pane(.second)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            switch model.picture {
            case .none: if model.isDone(.picture) { Notice("Done.", .good) }
            case .waiting: HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Waiting for your answer in the box of macOS…").font(.second).foregroundStyle(.pane(.second)) }.accessibilityElement(children: .combine)
            case .refused(let why): Notice(why, .warning)
            }
        } actions: {
            Spacer()
            if model.isDone(.picture) { Button("Continue") { model.advance() }.isMain() }
            else { Button("Take the Picture") { model.takePicture() }.isMain().disabled(model.picture == .waiting) }
        }
    }
}

private struct TaskStep: View {
    let model: SetupModel
    let close: () -> Void
    @State private var text = ""
    @FocusState private var isWriting: Bool
    /// Quick, harmless, and with apps every Mac has.
    static let examples = ["Open Calculator and work out 18% of 249", "Write “Hello from \(Brand.name)” in a new note", "Open Safari and look up tonight's weather"]

    var body: some View {
        StepPage(step: .task, title: title, lead: lead) {
            switch model.trial {
            case .running(let task):
                Card {
                    HStack(spacing: 10) {
                        Badge(face: Face(model.app.session.state), size: 26)
                        Text(model.app.session.state.label.isEmpty ? task : model.app.session.state.label).font(.words).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            case .ended(.completed(let words)): 
                Card { Notice(words.isEmpty ? "It is done." : words, .good) }
                if model.app.preferences.value.showsInMenuBar { Card { MenuBarQuestion(app: model.app) } }
            default:
                if let trouble { Card { Notice(trouble, .warning) } }
                VStack(spacing: 8) {
                    ForEach(Array(zip(Self.examples, ["plus.forwardslash.minus", "note.text", "cloud.sun"])), id: \.0) { example, symbol in
                        Button { model.start(example) } label: {
                            HStack(spacing: 11) {
                                Image(systemName: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(.pane(.link)).frame(width: 20)
                                Text(example).font(.words)
                                Spacer()
                                Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.pane(.second))
                            }
                            .accessibilityElement(children: .ignore).accessibilityLabel(example)
                        }
                        .accessibilityHint("Starts this task")
                    }
                }
                .buttonStyle(RowStyle())
                TextField("Your own task", text: $text, prompt: Text("Or something of your own").foregroundStyle(.pane(.second))).onSubmit { model.start(text) }
                    .textFieldStyle(.roundedBorder).controlSize(.large).focused($isWriting)
            }
        } actions: {
            switch model.trial {
            case .running: Spacer(); Button("Stop") { model.app.session.send(.stop) }
            case .ended(.completed): Spacer(); Button("Done", action: close).isMain()
            default:
                Button(model.isFinished ? "Close" : "Skip") { model.finish(); close() }
                Spacer()
                Button("Start") { model.start(text) }.isMain().disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var title: String {
        switch model.trial { case .running: "Working on it"; case .ended(.completed): "That was your first task"; default: "Try it" }
    }

    private var lead: String {
        switch model.trial {
        case .running: "Move the mouse whenever you want it back. Press Esc twice to stop."
        case .ended(.completed): "From now on, press \(ShortcutCheck.text(model.app.preferences.value.shortcut)) in any app and say what you need. What it may do and see is in Settings."
        default: "\(Brand.name) works with your mouse and keyboard, so let go of them for a moment. Move the mouse to take over."
        }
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

extension View {
    fileprivate func onPane() -> some View { background(.pane(.group), in: .rect(cornerRadius: Theme.Radius.large, style: .continuous)) }
    /// What Return does too. In our colour.
    fileprivate func isMain() -> some View { keyboardShortcut(.defaultAction).isMainButton() }
}

/// A whole line to press.
private struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }
    private struct Row: View {
        let configuration: Configuration
        @State private var isOver = false
        var body: some View {
            let isLit = isOver || configuration.isPressed, shape = RoundedRectangle(cornerRadius: Theme.Radius.large, style: .continuous)
            configuration.label.foregroundStyle(.pane(.ink)).padding(.horizontal, 14).padding(.vertical, 10).contentShape(.rect)
                .background(Color.pane(.group).shadow(.inner(color: .black.opacity(isLit ? 0.12 : 0), radius: 3)), in: shape).overlay { shape.strokeBorder(.pane(.line), lineWidth: 1) }
                .animation(.easeOut(duration: 0.12), value: isOver)
                .onHover { isOver = $0 }
        }
    }
}
