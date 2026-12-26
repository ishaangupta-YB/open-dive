import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import SwiftUI

extension SettingsPage {
    var title: String { switch self { case .general: "General"; case .model: "Model"; case .privacy: "Privacy"; case .limits: "Limits"; case .history: "History" } }
    var symbol: String { switch self { case .general: "gearshape.fill"; case .model: "brain"; case .privacy: "hand.raised.fill"; case .limits: "gauge.with.needle"; case .history: "clock.arrow.circlepath" } }
}

struct SettingsView: View {
    @Bindable var model: SettingsModel

    var body: some View {
        NavigationSplitView {
            List(SettingsPage.allCases, id: \.self, selection: Binding(get: { model.page }, set: { if let new = $0 { model.page = new } })) { page in
                Label { Text(page.title) } icon: { PageSign(page: page) }.padding(.vertical, 2).tag(page)
            }
            .navigationSplitViewColumnWidth(180)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch model.page {
                case .general: GeneralPage(model: model)
                case .model: ModelPage(model: model)
                case .privacy: PrivacyPage(model: model)
                case .limits: LimitsPage(model: model)
                case .history: HistoryPage(model: model)
                }
            }
            .formStyle(.grouped).navigationTitle(model.page.title)
        }
        .frame(minWidth: 640, minHeight: 420)
        .tint(Look.fill)
    }
}

/// As in System Settings: a white sign on a colour of its own.
private struct PageSign: View {
    let page: SettingsPage
    var body: some View {
        Image(systemName: page.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).frame(width: 21, height: 21)
            .background(color.gradient, in: .rect(cornerRadius: 5.5, style: .continuous)).accessibilityHidden(true)
    }
    private var color: Color { switch page { case .general: .gray; case .model: Look.fill; case .privacy: .green; case .limits: .orange; case .history: .indigo } }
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
    var body: some View { Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

// MARK: General

private struct GeneralPage: View {
    @Bindable var model: SettingsModel
    @State private var hasForgotten = false

    var body: some View {
        Form {
            Section {
                ShortcutRow(store: model.app.preferences)
                Picker("Bar", selection: $model.preferences.barPlace) {
                    Text("Left").tag(Preferences.BarPlace.left)
                    Text("Middle").tag(Preferences.BarPlace.center)
                    Text("Right").tag(Preferences.BarPlace.right)
                }
            }
            Section {
                Picker(selection: $model.preferences.pace) {
                    Text("Deliberate").tag(Preferences.Pace.deliberate)
                    Text("Balanced").tag(Preferences.Pace.balanced)
                    Text("Fast").tag(Preferences.Pace.fast)
                } label: { Explained("Action speed", "How fast the pointer moves and text appears. The model does not think faster.") }
                Picker(selection: $model.preferences.resume) {
                    Text("Wait for me").tag(Preferences.Resume.ask)
                    Text("Go on when I stop").tag(Preferences.Resume.automatic)
                } label: { Explained("After you took over", "Moving the mouse or typing pauses a task.") }
                DisplayPicker(display: $model.preferences.display)
            }
            Section("Voice") {
                Toggle(isOn: $model.usesVoice) { Explained("Let me speak", "Press ⌘D in the bar, or the microphone. This Mac turns speech into text, and the sound is neither sent nor kept.") }
                if model.usesVoice { Toggle(isOn: $model.preferences.speaksReplies) { Explained("Answer aloud", "Says how a task ended, while it listens.") } }
            }
            Section("Instructions for every task") {
                TextEditor(text: $model.preferences.instructions).font(.body).frame(height: 92).scrollContentBackground(.hidden)
                    .overlay(alignment: .topLeading) {
                        if model.preferences.instructions.isEmpty { Text("For example: Write British English. Use Firefox for the web.").foregroundStyle(.tertiary).padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true) }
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
        Picker(selection: $display) {
            Text("The display with the window in front").tag(String?.none)
            ForEach(names, id: \.self) { Text($0).tag(String?.some($0)) }
            if let display, !names.contains(display) { Text("\(display) (not connected)").tag(String?.some(display)) }
        } label: { if isAway { Explained("Work on", "Until it is back, the display with the window in front is used.") } else { Text("Work on") } }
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
                if !desk.hasKey, let page = desk.provider.keyPage { Link("Get a key from \(desk.provider.name)", destination: page) }
            }
            Section {
                ModelPicker(desk: desk)
                KeyTest(desk: desk)
            }
            if desk.provider.choices.count > 1 {
                Section {
                    Picker(selection: Binding(get: { model.preferences.strongerModel.map { ModelSpec($0).model } }, set: { desk.choose(stronger: $0) })) {
                        Text("Give up").tag(String?.none)
                        ForEach(desk.provider.choices.filter { $0.id != desk.spec.model }) { Text($0.label).tag(String?.some($0.id)) }
                    } label: { Explained("When it is stuck", "Another model takes over after two failures. It costs more.") }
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
            Text("\(desk.receiver.name) sees nothing yet").font(.headline)
            Text("While a task runs, pictures of your screen, the text of the window in front and what you ask for go to \(desk.facts.place).").font(.callout).fixedSize(horizontal: false, vertical: true)
            Button("Agree") { desk.agree() }.buttonStyle(PillStyle(isMain: true)).accessibilityLabel("Agree that \(desk.receiver.name) may see your screen")
        }
        .padding(.vertical, 2)
    }
}

// MARK: Privacy

private struct PrivacyPage: View {
    @Bindable var model: SettingsModel
    @State private var site = ""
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
                    TextField("Site", text: $site, prompt: Text("bank.example")).labelsHidden().accessibilityLabel("Site to hide").onSubmit(addSite).onChange(of: site) { isWrongSite = false }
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
            Button(action: remove) { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }.buttonStyle(.plain).accessibilityLabel("Remove \(name)")
        }
    }
}

private struct WindowPicker: View {
    let hidden: [Screens.Window], choose: (Screens.Window) -> Void
    @State private var windows: [Screens.Window] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Which window?").font(.headline)
            if windows.isEmpty { Text("No other window is open.").foregroundStyle(.secondary) }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(windows) { window in Button { choose(window) } label: { Text(window.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).padding(.vertical, 4) }
                }
            }
            .frame(maxHeight: 220)
        }
        .padding(14).frame(width: 300)
        .task { windows = Screens.windows().filter { !hidden.contains($0) } }
    }
}

// MARK: Limits

private struct LimitsPage: View {
    @Bindable var model: SettingsModel
    var body: some View {
        Form {
            Section("Every task ends after") {
                Count("Steps", "\(model.preferences.maxSteps)") { Stepper("Steps", value: $model.preferences.maxSteps, in: 5...200, step: 5) }
                Count("Minutes", "\(model.preferences.maxMinutes)") { Stepper("Minutes", value: $model.preferences.maxMinutes, in: 1...60) }
                DollarRow(dollars: $model.preferences.maxTaskDollars, usual: 0.50, step: 0.25)
            }
            Section("All tasks together, until \(Brand.name) quits") {
                DollarRow(dollars: $model.preferences.maxSessionDollars, usual: 5, step: 1)
                Hint("Counted from the list prices of your provider. A model whose price is unknown ends a task that has a limit in dollars. Set a limit with your provider too.")
            }
        }
    }
}

/// A number with its stepper beside it, on the right like every other value.
private struct Count<Control: View>: View {
    let title: String, value: String
    let stepper: Control
    init(_ title: String, _ value: String, @ViewBuilder _ stepper: () -> Control) { (self.title, self.value, self.stepper) = (title, value, stepper()) }
    var body: some View {
        LabeledContent(title) { HStack(spacing: 8) { Text(value).monospacedDigit(); stepper.labelsHidden().accessibilityValue(value) } }
    }
}

private struct DollarRow: View {
    @Binding var dollars: Double?
    let usual: Double, step: Double
    var body: some View {
        Toggle("Limit in dollars", isOn: Binding(get: { dollars != nil }, set: { dollars = $0 ? usual : nil }))
        if let now = dollars {
            Count("Dollars", now.formatted(.currency(code: "USD").presentation(.narrow))) { Stepper("Dollars", value: Binding(get: { now }, set: { dollars = $0 }), in: step...500, step: step) }
        } else { Notice("No limit. A task that goes in circles costs until its steps run out.", .caution) }
    }
}
