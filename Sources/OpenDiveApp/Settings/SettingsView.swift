import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import SwiftUI

extension SettingsPage {
    var name: String { switch self { case .general: "General"; case .model: "AI"; case .voice: "Voice"; case .control: "Control"; case .privacy: "Privacy & Permissions"; case .advanced: "Advanced" } }
    var symbol: String { switch self { case .general: "gearshape"; case .model: "sparkles"; case .voice: "waveform"; case .control: "hand.raised"; case .privacy: "lock.shield"; case .advanced: "ellipsis.circle" } }
}

extension MainPage {
    var name: String { switch self { case .home: "Home"; case .history: "History" } }
    var symbol: String { switch self { case .home: "house"; case .history: "clock.arrow.circlepath" } }
}

struct SettingsView: View {
    @Bindable var model: SettingsModel
    var body: some View {
        Pages(pages: SettingsPage.allCases.map { ($0, $0.name, $0.symbol) }, page: $model.page) {
            switch model.page {
            case .general: GeneralPage(model: model)
            case .model: ModelPage(model: model)
            case .voice: VoicePage(model: model)
            case .control: ControlPage(model: model)
            case .privacy: PrivacyPage(model: model)
            case .advanced: AdvancedPage(model: model)
            }
        }
    }
}

/// What opens when somebody starts the app.
struct MainView: View {
    @Bindable var model: SettingsModel
    var body: some View {
        Pages(pages: MainPage.allCases.map { ($0, $0.name, $0.symbol) }, page: $model.mainPage) {
            switch model.mainPage {
            case .home: HomePage(model: model)
            case .history: HistoryPage(model: model)
            }
        }
    }
}

// MARK: General

private struct GeneralPage: View {
    @Bindable var model: SettingsModel

    var body: some View {
        Form {
            Section {
                Choice("Appearance", selection: $model.preferences.appearance, [(.system, "Same as the Mac"), (.light, "Light"), (.dark, "Dark")])
                ShortcutRow(store: model.app.preferences)
            }
            Section {
                Choice("Bar", hint: "At the top of the screen.", selection: $model.preferences.barPlace, [(.left, "Left"), (.center, "Middle"), (.right, "Right")])
                Choice("Answers", hint: "Where a card shows what \(Brand.name) says.", selection: $model.preferences.replyPlace, [(.bottomRight, "Lower right"), (.bottomLeft, "Lower left"), (.hidden, "Nowhere")])
                Toggle(isOn: $model.preferences.showsInMenuBar) { Explained("Show in menu bar", "Without it, the icon in the Dock and \(ShortcutCheck.text(model.preferences.shortcut)) lead to everything.") }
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
    @Bindable var model: SettingsModel
    @State private var hasForgotten = false

    var body: some View {
        let desk = model.desk
        Form {
            Section {
                ProviderPicker(desk: desk)
                if let warning = desk.warning { WarningBox(warning) }
                if !desk.hasConsent { AgreeRow(desk: desk) }
                KeyRow(desk: desk) { desk.test() }
                if !desk.hasKey, let page = desk.provider.keyPage { Link("Get a key from \(desk.provider.name)", destination: page).asLink() }
                if desk.provider.id == "anthropic" { Hint("Claude plans such as Pro and Max cannot be used inside other apps. With Max, Ultra or Team you may have a monthly credit for keys: look at claude.ai, Settings, Billing.") }
            }
            Section {
                ModelPicker(desk: desk)
                KeyTest(desk: desk)
            }
            if desk.choices.count > 1 {
                Section {
                    Choice("When it is stuck", hint: "Another model takes over after two failures. It costs more.",
                           selection: Binding(get: { model.preferences.strongerModel.map { ModelSpec($0).model } }, set: { desk.choose(stronger: $0) }),
                           [(nil, "Give up")] + desk.choices.filter { $0.id != desk.spec.model }.map { ($0.id, $0.label) })
                }
            }
            Section("Instructions for every task") {
                TextEditor(text: $model.preferences.instructions).font(.words).frame(height: 92).scrollContentBackground(.hidden)
                    .overlay(alignment: .topLeading) {
                        if model.preferences.instructions.isEmpty { Text("For example: Write British English. Use Firefox for the web.").foregroundStyle(.pane(.second)).padding(.leading, 5).allowsHitTesting(false).accessibilityHidden(true) }
                    }
                    .accessibilityLabel("Instructions for every task")
                    // A tab inside these words means nothing, and somebody without a mouse would be caught here.
                    .onKeyPress(keys: [.tab]) { press in
                        let window = NSApp.keyWindow
                        if press.modifiers.contains(.shift) { window?.selectPreviousKeyView(nil) } else { window?.selectNextKeyView(nil) }
                        return .handled
                    }
                Hint("Sent to the model with each task. They cannot switch off a question or a limit.")
            }
            Section {
                LabeledContent {
                    Button("Forget") { model.app.session.send(.forget); hasForgotten = true }.accessibilityLabel("Forget what was said in this session")
                } label: { Explained("Memory of this session", hasForgotten ? "Forgotten. The next task starts fresh." : "Helps with “now do the same for…”.") }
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
            Button("Agree") { desk.agree() }.isMainButton().accessibilityLabel("Agree that \(desk.receiver.name) may see your screen")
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
            PermissionSections(model: model)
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
                    TextField("Site", text: $site, prompt: Text("bank.example").foregroundStyle(.pane(.second))).labelsHidden().textFieldStyle(.roundedBorder).focused($isWriting).accessibilityLabel("Site to hide").onSubmit(addSite).onChange(of: site) { isWrongSite = false }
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
            Button(action: remove) { Image(systemName: "minus.circle.fill").foregroundStyle(.pane(.second)) }.buttonStyle(.borderless).accessibilityLabel("Remove \(name)")
        }
    }
}

private struct WindowPicker: View {
    let hidden: [Screens.Window], choose: (Screens.Window) -> Void
    @State private var windows: [Screens.Window] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Which window?").font(.strong)
            if windows.isEmpty { Text("No other window is open.").foregroundStyle(.pane(.second)) }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(windows) { window in Button { choose(window) } label: { Text(window.name).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain).padding(.vertical, 4) }
                }
            }
            .frame(maxHeight: 220)
        }
        .padding(14).frame(width: 300).foregroundStyle(.pane(.ink))
        .task { windows = Screens.windows().filter { !hidden.contains($0) } }
    }
}

// MARK: Control

private struct ControlPage: View {
    @Bindable var model: SettingsModel
    @State private var isSure = false
    var body: some View {
        Form {
            Section("When does it ask you?") {
                Picker("When does it ask you?", selection: Binding(get: { model.preferences.approvals }, set: { choose($0) })) {
                    ForEach(Preferences.Approvals.allCases, id: \.self) { mode in
                        VStack(alignment: .leading, spacing: 2) { Text(verbatim: mode.name); Hint(mode.hint) }.padding(.vertical, 3).accessibilityElement(children: .combine).tag(mode)
                    }
                }
                .pickerStyle(.radioGroup).labelsHidden()
                if model.preferences.neverAsks, model.usesVoice { Notice("Voice is on as well. Whatever is said near this Mac could do it too.", .warning) }
                Hint("In all three it asks when the AI service itself warns about a step. Passwords, terminals and security settings stay off limits.")
            }
            .disabled(model.isProving)
            if !model.grants.isEmpty {
                Section("Always allowed") {
                    ForEach(model.grants) { grant in
                        LabeledContent { Button("Ask Again") { Task { await model.revoke(grant) } }.accessibilityLabel("Ask again before: \(grant.words)") } label: {
                            Explained(grant.words, "Since \(grant.created.formatted(date: .abbreviated, time: .shortened))")
                        }
                    }
                }
            }
            Section("While it works") {
                Choice("Action speed", hint: "How fast the pointer moves and text appears. The model does not think faster.", selection: $model.preferences.pace, Preferences.Pace.allCases.map { ($0, $0.name) })
                Choice("After you took over", hint: "Moving the mouse or typing pauses a task.", selection: $model.preferences.resume, [(.ask, "Wait for me"), (.automatic, "Go on when I stop")])
                DisplayPicker(display: $model.preferences.display)
            }
            Section("Every task ends after") {
                Count("Steps", $model.preferences.maxSteps, in: 5...200, step: 5)
                Count("Minutes", $model.preferences.maxMinutes, in: 1...60, step: 1)
                DollarRow(dollars: $model.preferences.maxTaskDollars, usual: 0.50, step: 0.25)
            }
            Section("All tasks together, until \(Brand.name) quits") {
                DollarRow(dollars: $model.preferences.maxSessionDollars, usual: 5, step: 1)
                Hint("Counted from the list prices of your provider. A model whose price is unknown ends a task that has a limit in dollars. Set a limit with your provider too.")
            }
        }
        .task { await model.loadHistory() }
        .alert("Let it work on its own?", isPresented: $isSure) {
            Button("Never Ask Me", role: .destructive) { Task { await model.neverAskAgain() } }
            Button("Cancel", role: .cancel) {}.keyboardShortcut(.defaultAction)
        } message: { Text("\(Brand.name) will send, pay, install and delete without a question. macOS asks for Touch ID or your password first.") }
    }

    private func choose(_ mode: Preferences.Approvals) { if mode == .never { if !model.preferences.neverAsks { isSure = true } } else { model.preferences.approvals = mode } }
}

extension Preferences.Approvals {
    var name: String { switch self { case .everything: "Ask about every risky step"; case .important: "Ask only about what matters"; case .never: "Autonomous" } }
    var hint: String {
        switch self {
        case .everything: "Also when it is not clear what a button does. Safest, and slow with small models."
        case .important: "Sending, paying, deleting, installing, sharing, uploading, signing in. Searching, clicking and typing just happen."
        case .never: "Never asks. It sends, pays and deletes by itself. A page or email that fools the model could do that too."
        }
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

// MARK: Advanced

private struct AdvancedPage: View {
    @Bindable var model: SettingsModel
    @State private var looks: (seen: Int, of: Int)?
    var body: some View {
        Form {
            Section("For finding bugs") {
                Toggle(isOn: $model.preferences.recordsForDebugging) { Explained("Keep pictures and prompts on this Mac", "Leave this off, unless you are looking for a mistake together with somebody.") }
                if let looks {
                    LabeledContent { Text(looks.of == 0 ? "None yet" : "\(looks.seen) of \(looks.of)").monospacedDigit() } label: {
                        Explained("Looks with a picture", "Of the last ones, since the app was opened. Without a picture the AI only has the names on the screen.")
                    }
                }
                if model.preferences.recordsForDebugging {
                    WarningBox("Everything the model sees is now written to disk: pictures of your screen, and all text on it. The bar shows it all the time. Clear History deletes it.")
                }
            }
            Section {
                LabeledContent { Button("Open Setup…") { model.app.show(.setup) } } label: { Explained("Setup, step by step", "The same as on the first day.") }
            }
            AboutSections()
        }
        .task { while !Task.isCancelled { looks = await model.app.desktop?.lookRecord(); try? await Task.sleep(for: .seconds(2)) } }
    }
}
