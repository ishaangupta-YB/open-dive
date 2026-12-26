import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import SwiftUI

extension SettingsPage {
    var title: String { switch self { case .general: "General"; case .model: "Model"; case .privacy: "Privacy"; case .limits: "Limits"; case .history: "History" } }
    var symbol: String { switch self { case .general: "gearshape"; case .model: "brain"; case .privacy: "hand.raised"; case .limits: "gauge.with.needle"; case .history: "clock.arrow.circlepath" } }
}

struct SettingsView: View {
    @Bindable var model: SettingsModel

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(page: $model.page)
            VStack(alignment: .leading, spacing: 14) {
                Text(model.page.title).font(.title).foregroundStyle(.theme(.foreground)).padding(.leading, 26).padding(.top, 18).accessibilityAddTraits(.isHeader)
                Group {
                    switch model.page {
                    case .general: GeneralPage(model: model)
                    case .model: ModelPage(model: model)
                    case .privacy: PrivacyPage(model: model)
                    case .limits: LimitsPage(model: model)
                    case .history: HistoryPage(model: model)
                    }
                }
                .formStyle(ThemedForm()).id(model.page)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(.theme(.background))
        }
        .frame(minWidth: 640, minHeight: 420)
        .foregroundStyle(.theme(.foreground)).tint(.theme(.link)).ignoresSafeArea()
    }
}

/// The pages. The buttons of the window lie over its upper end.
private struct Sidebar: View {
    @Binding var page: SettingsPage
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsPage.allCases, id: \.self) { SidebarRow(page: $0, isChosen: $0 == page, choose: { page = $0 }) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10).padding(.top, 52).padding(.bottom, 10)
        .frame(width: 180).frame(maxHeight: .infinity)
        .background(.theme(.sidebar))
        .overlay(alignment: .trailing) { Color.theme(.sidebarBorder).frame(width: 1) }
        .accessibilityElement(children: .contain).accessibilityLabel("Pages")
    }
}

private struct SidebarRow: View {
    let page: SettingsPage, isChosen: Bool, choose: (SettingsPage) -> Void
    @State private var isOver = false
    var body: some View {
        Button { choose(page) } label: {
            HStack(spacing: 9) {
                Image(systemName: page.symbol).font(.system(size: 13, weight: .medium)).frame(width: 18).accessibilityHidden(true)
                Text(page.title).font(.system(size: 13, weight: .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(.theme(isChosen ? .sidebarAccentForeground : .sidebarForeground))
            .padding(.horizontal, 9).frame(height: 30)
            .background(Color.theme(.sidebarAccent).opacity(isChosen ? 1 : isOver ? 0.5 : 0), in: .rect(cornerRadius: Theme.Radius.medium)).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { isOver = $0 }.accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A name with a short explanation under it. The label of a control in a grouped form.
struct Explained: View {
    let title: String, hint: String
    init(_ title: String, _ hint: String) { (self.title, self.hint) = (title, hint) }
    var body: some View {
        Text(title)
        Text(hint)
    }
}

/// A short explanation of a whole section.
struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.second).foregroundStyle(.theme(.mutedForeground)).lineSpacing(1).fixedSize(horizontal: false, vertical: true) }
}

// MARK: General

private struct GeneralPage: View {
    @Bindable var model: SettingsModel
    @State private var hasForgotten = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Appearance") { Segments(title: "Appearance", items: [(.system, "System"), (.light, "Light"), (.dark, "Dark")], selection: $model.preferences.appearance) }
                ShortcutRow(store: model.app.preferences)
                Choice("Bar", selection: $model.preferences.barPlace, [(.left, "Left"), (.center, "Middle"), (.right, "Right")])
            }
            Section {
                Choice("Action speed", hint: "How fast the pointer moves and text appears. The model does not think faster.", selection: $model.preferences.pace, Preferences.Pace.allCases.map { ($0, $0.name) })
                Choice("After you took over", hint: "Moving the mouse or typing pauses a task.", selection: $model.preferences.resume, [(.ask, "Wait for me"), (.automatic, "Go on when I stop")])
                DisplayPicker(display: $model.preferences.display)
            }
            Section("Voice") {
                Toggle(isOn: $model.usesVoice) { Explained("Let me speak", "This Mac turns speech into text, and the sound is neither sent nor kept.") }
                if model.usesVoice {
                    ShortcutRow(store: model.app.preferences, title: "Hold to speak", hint: "Speak while you hold it, in any app. A tap listens without it.", key: \.talkShortcut)
                    Choice("After a tap", hint: "Also for the microphone in the bar and ⌘D.", selection: $model.preferences.keepsListening, [(false, "Listen for one sentence"), (true, "Listen until I turn it off")])
                }
                Choice("Answer aloud", hint: "Important updates are how a task ended, and a step that needs your OK.", selection: $model.preferences.replies, [(.off, "Never"), (.updates, "Important updates"), (.full, "Everything it says")])
            }
            Section("Instructions for every task") {
                TextEditor(text: $model.preferences.instructions).font(.words).frame(height: 92).scrollContentBackground(.hidden)
                    .overlay(alignment: .topLeading) {
                        if model.preferences.instructions.isEmpty { Text("For example: Write British English. Use Firefox for the web.").foregroundStyle(.theme(.mutedForeground)).padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true) }
                    }
                    .accessibilityLabel("Instructions for every task")
                Hint("Sent to the model with each task. They cannot switch off a question or a limit.")
            }
            Section {
                LabeledContent {
                    Button("Forget") { model.app.session.send(.forget); hasForgotten = true }.accessibilityLabel("Forget what was said in this session")
                } label: { Explained("Memory of this session", hasForgotten ? "Forgotten. The next task starts fresh." : "Helps with “now do the same for…”.") }
                LabeledContent {
                    Button("Open Setup…") { model.app.show(.setup) }
                } label: { Explained("Permissions", "What macOS allows, step by step.") }
            }
        }
    }
}

private struct DisplayPicker: View {
    @Binding var display: String?
    @State private var names: [String] = []

    var body: some View {
        Choice("Work on", hint: isAway ? "Until it is back, the display with the window in front is used." : nil, selection: $display,
               [(nil, "The display with the window in front")] + names.map { ($0, $0) } + (display.map { names.contains($0) ? [] : [($0, "\($0) (not connected)")] } ?? []))
        .task {
            names = Screens.displays
            for await _ in NotificationCenter.default.notifications(named: NSApplication.didChangeScreenParametersNotification).map({ _ in () }) { names = Screens.displays }
        }
    }

    private var isAway: Bool { display.map { !names.isEmpty && !names.contains($0) } ?? false }
}

// MARK: Model

private struct ModelPage: View {
    let model: SettingsModel

    var body: some View {
        let desk = model.desk
        Form {
            Section {
                ProviderPicker(desk: desk)
                if let warning = desk.warning { WarningBox(warning) }
                if !desk.hasConsent { AgreeRow(desk: desk) }
                KeyRow(desk: desk) { desk.test() }
                if !desk.hasKey, let page = desk.provider.keyPage { Link("Get a key from \(desk.provider.name)", destination: page).asLink() }
            }
            Section {
                ModelPicker(desk: desk)
                KeyTest(desk: desk)
            }
            if desk.provider.choices.count > 1 {
                Section {
                    Choice("When it is stuck", hint: "Another model takes over after two failures. It costs more.",
                           selection: Binding(get: { model.preferences.strongerModel.map { ModelSpec($0).model } }, set: { desk.choose(stronger: $0) }),
                           [(nil, "Give up")] + desk.provider.choices.filter { $0.id != desk.spec.model }.map { ($0.id, $0.label) })
                }
            }
            Section("What \(desk.receiver.name) does with your screen") { FactsView(facts: desk.facts) }
        }
    }
}

/// Another provider sees nothing before the person has said yes to it.
struct AgreeRow: View {
    let desk: ModelDesk
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(desk.receiver.name) sees nothing yet").font(.strong)
            Text("While a task runs, pictures of your screen, the text of the window in front and what you ask for go to \(desk.facts.place).").font(.second).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
            Button("Agree") { desk.agree() }.buttonStyle(WordStyle(isMain: true)).accessibilityLabel("Agree that \(desk.receiver.name) may see your screen")
        }
        .padding(.vertical, 2)
    }
}

// MARK: Privacy

private struct PrivacyPage: View {
    @Bindable var model: SettingsModel
    @State private var site = ""
    @FocusState private var isWriting: Bool
    @State private var isWrongSite = false
    @State private var isChoosing = false
    @State private var isPickingWindow = false

    var body: some View {
        Form {
            Section("Who sees your screen") {
                if let consent = model.preferences.consent, model.desk.hasConsent {
                    LabeledContent {
                        Button("Withdraw") { model.desk.withdraw() }.accessibilityLabel("Withdraw your consent for \(model.desk.receiver.name)")
                    } label: { Explained("\(model.desk.receiver.name), while a task runs", "You agreed on \(consent.date.formatted(date: .long, time: .omitted)). If you withdraw, a running task ends, and nothing is looked at or sent any more.") }
                } else { AgreeRow(desk: model.desk) }
            }
            Section("Hidden apps") {
                ForEach(model.preferences.excludedApps.sorted(), id: \.self) { id in
                    let app = InstalledApp(id)
                    Removable(name: app.name) {
                        HStack { if let icon = app.icon { Image(nsImage: icon).resizable().frame(width: 20, height: 20).accessibilityHidden(true) }; Text(app.name).lineLimit(1).truncationMode(.middle).help(id) }
                    } remove: { model.preferences.excludedApps.remove(id) }
                }
                Button("Add an App…") { isChoosing = true }
                Hint("Not read, not shown, not used. Password managers, wallets and the password boxes of macOS are always hidden.")
            }
            .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.application]) { if case .success(let url) = $0 { model.hide(app: url) } }
            .fileDialogDefaultDirectory(URL(filePath: "/Applications"))
            Section("Hidden sites") {
                ForEach(model.preferences.excludedSites.sorted(), id: \.self) { host in
                    Removable(name: host) { Text(host).lineLimit(1).truncationMode(.middle) } remove: { model.preferences.excludedSites.remove(host) }
                }
                HStack {
                    TextField("Site", text: $site, prompt: Text("bank.example").foregroundStyle(.theme(.mutedForeground))).labelsHidden().padding(.horizontal, 10).frame(minHeight: 30).onField(isFocused: isWriting).focused($isWriting).accessibilityLabel("Site to hide").onSubmit(addSite).onChange(of: site) { isWrongSite = false }
                    Button("Add", action: addSite).disabled(site.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityLabel("Add the site")
                }
                if isWrongSite { Notice("This is not the address of a site.", .warning) }
                Hint("With everything that ends in it, such as www.bank.example. The whole window is hidden while it shows such a page.")
            }
            Section("Windows") {
                Toggle(isOn: $model.preferences.hidesPrivateBrowsing) { Explained("Hide private browsing", "In Safari, Chrome, Firefox, Edge and Brave. A best effort: browsers only say so in the title of the window.") }
                ForEach(model.hiddenWindows) { window in Removable(name: window.name) { Text(window.name).lineLimit(1).truncationMode(.middle) } remove: { model.show(window) } }
                LabeledContent {
                    Button("Hide a Window…") { isPickingWindow = true }
                        .popover(isPresented: $isPickingWindow, arrowEdge: .leading) { WindowPicker(hidden: model.hiddenWindows) { model.hide($0); isPickingWindow = false } }
                } label: { Explained("Single windows", "Hidden until they close. Notifications are never in a picture.") }
            }
            Section("For finding bugs") {
                Toggle(isOn: $model.preferences.recordsForDebugging) { Explained("Keep pictures and prompts on this Mac", "Leave this off, unless you are looking for a mistake together with somebody.") }
                if model.preferences.recordsForDebugging {
                    WarningBox("Everything the model sees is now written to disk: pictures of your screen, and all text on it. The bar shows it all the time. Clear History deletes it.")
                }
            }
        }
    }

    private func addSite() { if model.hide(site: site) { site = "" } else { isWrongSite = true } }
}

extension Screens.Window { var name: String { title.isEmpty ? app : "\(app): \(title)" } }

private struct Removable<Content: View>: View {
    let name: String
    @ViewBuilder let content: Content
    let remove: () -> Void
    var body: some View {
        HStack {
            content
            Spacer()
            Button(action: remove) { Image(systemName: "minus.circle.fill").foregroundStyle(.theme(.mutedForeground)) }.buttonStyle(.plain).accessibilityLabel("Remove \(name)")
        }
    }
}

private struct WindowPicker: View {
    let hidden: [Screens.Window], choose: (Screens.Window) -> Void
    @State private var windows: [Screens.Window] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Which window?").font(.strong)
            if windows.isEmpty { Text("No other window is open.").foregroundStyle(.theme(.mutedForeground)) }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(windows) { window in Button { choose(window) } label: { Text(window.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).padding(.vertical, 4) }
                }
            }
            .frame(maxHeight: 220)
        }
        .padding(14).frame(width: 300).background(.theme(.popover)).foregroundStyle(.theme(.popoverForeground))
        .task { windows = Screens.windows().filter { !hidden.contains($0) } }
    }
}

// MARK: Limits

private struct LimitsPage: View {
    @Bindable var model: SettingsModel
    @State private var isSure = false
    var body: some View {
        Form {
            Section("Every task ends after") {
                Count("Steps", $model.preferences.maxSteps, in: 5...200, step: 5)
                Count("Minutes", $model.preferences.maxMinutes, in: 1...60, step: 1)
                DollarRow(dollars: $model.preferences.maxTaskDollars, usual: 0.50, step: 0.25)
            }
            Section("All tasks together, until \(Brand.name) quits") {
                DollarRow(dollars: $model.preferences.maxSessionDollars, usual: 5, step: 1)
                Hint("Counted from the list prices of your provider. A model whose price is unknown ends a task that has a limit in dollars. Set a limit with your provider too.")
            }
            Section("Questions") {
                Toggle(isOn: Binding(get: { model.preferences.neverAsks }, set: { if $0 { isSure = true } else { model.askAgain() } })) {
                    Explained("Never ask me", "Sends, pays, installs and deletes without a question. A page or email that fools the model could do that too.")
                }
                .disabled(model.isProving)
                if model.preferences.neverAsks, model.usesVoice { Notice("Voice is on as well. Whatever is said near this Mac could do it too.", .warning) }
                Hint("Still asks when the AI service itself warns about a step. Passwords, terminals and security settings stay off limits.")
            }
        }
        .alert("Never ask before a risky step?", isPresented: $isSure) {
            Button("Never Ask", role: .destructive) { Task { await model.neverAskAgain() } }
            Button("Cancel", role: .cancel) {}.keyboardShortcut(.defaultAction)
        } message: { Text("\(Brand.name) will send, pay, install and delete without a question. macOS asks for Touch ID or your password first.") }
    }
}

private struct DollarRow: View {
    @Binding var dollars: Double?
    let usual: Double, step: Double
    var body: some View {
        Toggle("Limit in dollars", isOn: Binding(get: { dollars != nil }, set: { dollars = $0 ? usual : nil }))
        if let now = dollars {
            Count("Dollars", dollars: now, step: step, most: 500) { dollars = $0 }
        } else { Notice("No limit. A task that goes in circles costs until its steps run out.", .caution) }
    }
}
