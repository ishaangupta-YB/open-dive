import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import SwiftUI

/// Providers in the order of how much we know about them.
struct ProviderPicker: View {
    let desk: ModelDesk
    var title = "Provider"

    var body: some View {
        Choice(title, selection: Binding(get: { desk.provider.id }, set: { desk.choose(provider: $0) }), parts: [
            part("Tried by us", Provider.all.filter { $0.isVerifiedByUs }),
            part("Not verified by us yet", Provider.all.filter { !$0.isVerifiedByUs && !$0.isLocal }),
            part("On this Mac, not verified by us yet", Provider.all.filter { $0.isLocal }),
        ])
    }

    private func part(_ name: String, _ providers: [Provider]) -> Choice<String>.Part { .init(name: name, items: providers.map { (value: $0.id, name: $0.fullName) }) }
}

/// Where the key is, or a place to paste one.
struct KeyRow: View {
    let desk: ModelDesk
    /// In setup it is the only thing to do.
    var takesFocus = false
    /// Called when a new key was saved.
    var onSave: () -> Void = {}
    @State private var typed = ""
    @State private var isReplacing = false
    @FocusState private var isFocused: Bool

    var body: some View {
        if desk.provider.isPlan { PlanRow(desk: desk) } else if desk.provider.isLocal {
            LabeledContent("Key") { Text("None needed").foregroundStyle(.pane(.second)) }
        } else if case .environment(let name) = desk.origin {
            LabeledContent("Key") { Text("Taken from the environment, \(Text(name).font(.second.monospaced()))").foregroundStyle(.pane(.second)) }
        } else if desk.origin == .vault, !isReplacing {
            LabeledContent("Key") {
                HStack {
                    Text("In your Keychain").foregroundStyle(.pane(.second))
                    Button("Replace…") { isReplacing = true }.accessibilityLabel("Replace the key for \(desk.provider.name)")
                    Button("Delete", role: .destructive) { desk.deleteKey() }.accessibilityLabel("Delete the key for \(desk.provider.name)")
                }
            }
        } else {
            LabeledContent("Key") {
                HStack {
                    SecureField("Key", text: $typed, prompt: Text("Paste your \(desk.provider.name) key").foregroundStyle(.pane(.second))).labelsHidden().frame(minWidth: 180).textFieldStyle(.roundedBorder)
                        .accessibilityLabel("API key for \(desk.provider.name)").onSubmit(save).focused($isFocused).onAppear { isFocused = takesFocus || isReplacing }
                    Button("Save", action: save).disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if isReplacing { Button("Cancel") { (typed, isReplacing) = ("", false) } }
                }
            }
        }
        if let problem = desk.problem { Notice(problem, .warning) }
    }

    private func save() {
        desk.save(key: typed)
        (typed, isReplacing) = ("", false)
        if desk.problem == nil { onSave() }
    }
}

/// The person's own ChatGPT plan. The words follow https://developers.openai.com/siwc/ui-ux-guidelines, without OpenAI's logo.
struct PlanRow: View {
    @Bindable var desk: ModelDesk
    private static let usage = URL(string: "https://chatgpt.com/settings/usage")!

    var body: some View {
        if desk.isSignedIn {
            LabeledContent {
                HStack {
                    Link("Manage usage", destination: Self.usage).asLink()
                    Button("Sign Out") { desk.signOut() }.accessibilityLabel("Sign out of ChatGPT")
                }
            } label: { Explained("Using ChatGPT plan", "Each request counts toward the limits of your plan, which all your apps share.") }
                .alert("You’re using your ChatGPT plan", isPresented: $desk.saysPlanIsUsed) {
                    Button("Got it") {}.keyboardShortcut(.defaultAction)
                } message: { Text("Tasks of \(Brand.name) use your ChatGPT plan from now on. When its limit is reached the task stops, and nothing is charged to a key. You see and limit the usage in ChatGPT’s settings.") }
        } else if desk.isSigningIn {
            HStack {
                ProgressView().controlSize(.small)
                Text("Waiting for your browser…")
                Spacer()
                Button("Cancel") { desk.cancelSignIn() }
            }
            if desk.signInBrowser == .system && Permissions.canSignInWithChrome {
                Hint("If Safari blocks the return to 127.0.0.1, cancel here and choose Google Chrome for sign-in.")
            }
        } else {
            if Permissions.canSignInWithChrome {
                Choice("Sign-in browser", hint: "Choose Google Chrome if Safari’s HTTPS-Only mode blocks the return to this Mac.",
                       selection: $desk.signInBrowser, [(.system, "Default browser"), (.chrome, "Google Chrome")])
            }
            LabeledContent { Button("Continue with ChatGPT") { desk.signIn() }.isMainButton().disabled(desk.isLoadingModels) } label: {
                Explained("Use your ChatGPT plan", "You sign in at OpenAI in your browser. \(Brand.name) sees neither your password nor your chats. Voice is not part of it.")
            }
        }
    }
}

/// The model by name, or typed in for one we do not know.
struct ModelPicker: View {
    let desk: ModelDesk
    @State private var typed: String?
    @FocusState private var isFocused: Bool

    var body: some View {
        let known = desk.choices, isKnown = known.contains { $0.id == desk.spec.model }
        if desk.provider.isPlan {
            if desk.isLoadingModels {
                Hint("Checking your ChatGPT account for available models…")
            } else if desk.isSignedIn {
                HStack {
                    Hint(desk.planModels.isEmpty ? "Showing built-in suggestions. Availability depends on your plan." : "Models listed by your ChatGPT account.")
                    Spacer()
                    Button("Refresh models") { desk.reloadPlan() }.asLink()
                }
            } else {
                Hint("Sign in to see which models your plan offers.")
            }
        }
        if !known.isEmpty {
            Choice("Model", selection: Binding(get: { typed == nil && isKnown ? desk.spec.model : "" }, set: { id in
                typed = id.isEmpty ? desk.spec.model : nil
                if !id.isEmpty { desk.choose(model: id) }
            }), known.map { ($0.id, $0.label) } + [("", "Another model…")])
        }
        if known.isEmpty || typed != nil || !isKnown {
            TextField("Model name", text: Binding(get: { typed ?? desk.spec.model }, set: { typed = $0 }), prompt: Text(desk.provider.isLocal ? "The name of a model you have installed" : "As \(desk.provider.name) writes it").foregroundStyle(.pane(.second)))
                .labelsHidden().textFieldStyle(.roundedBorder).focused($isFocused)
                .onSubmit { typed.map { desk.choose(model: $0) } }
                .onChange(of: typed) { _, new in if let new { desk.choose(model: new) } }
        }
    }
}

extension ModelChoice {
    var label: String { speed.map { "\(name) · \($0.words)" } ?? name }
}
extension ModelInfo.Speed {
    var words: String { switch self { case .fastest: "fastest"; case .balanced: "balanced"; case .strongest: "strongest, slower" } }
}

/// The button that tests the key, and the plain truth about the result.
struct KeyTest: View {
    let desk: ModelDesk

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button(desk.provider.isLocal || desk.provider.isPlan ? "Test this model" : "Test this key") { desk.test() }
                    .disabled(!desk.hasConsent || !desk.hasKey || desk.standing == .checking || desk.spec.model.isEmpty)
                if desk.standing == .checking { ProgressView().controlSize(.small).accessibilityLabel("Testing") }
                Spacer(minLength: 0)
            }
            status
        }
    }

    @ViewBuilder private var status: some View {
        switch desk.standing {
        case .checking: Notice("Asking \(desk.provider.name)…", .plain)
        case .works(let check): Notice("Works. \(desk.model.name) answered in \(seconds(check)), \(check.date.formatted(date: .abbreviated, time: .shortened)).", .good)
        case .keyWorks(let check):
            let name = ModelChoice(id: ModelSpec(check.spec).model).name
            Notice(desk.provider.isPlan ? "Your ChatGPT plan worked with \(name). This model hasn’t been tested yet." : "The key works. It was tested with \(name), not with this model.", .good)
        case .failed(let problem): Notice(problem, .warning)
        case .untested: Notice("Not tested yet. The test sends one short sentence and a drawn picture, nothing from your screen.", .plain)
        case .unverified: Notice("Not verified by us yet: we had no way to try \(desk.provider.name) directly. Test it before you rely on it.", .caution)
        }
    }

    private func seconds(_ check: KeyCheck) -> String { "\((check.seconds ?? 0).formatted(.number.precision(.fractionLength(1)))) seconds" }
}

/// What the provider says about keeping, training and place, with the pages it says it on (S-33).
struct FactsView: View {
    let facts: ProviderFacts

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) {
            row("Kept", facts.retention)
            row("Training", facts.training)
            row("Where", facts.region)
        }
        .font(.second)
        Text(facts.checked.map { "Read on \($0) on the provider's own pages. They can change." } ?? "Nobody has read the provider's pages for this app yet.").font(.small).foregroundStyle(.pane(.second))
    }

    private func row(_ name: String, _ fact: ProviderFacts.Fact) -> some View {
        GridRow {
            Text(name).foregroundStyle(.pane(.second)).gridColumnAlignment(.trailing)
            VStack(alignment: .leading, spacing: 1) {
                Text(fact.text).fixedSize(horizontal: false, vertical: true)
                Link(fact.source.host() ?? "Source", destination: fact.source).asLink().font(.small).accessibilityLabel("Source for \(name): \(fact.source.host() ?? "")")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }
}

/// One line with a sign that says how to take it. The sign has a shape of its own, not only a colour.
struct Notice: View {
    enum Tone { case plain, good, caution, warning }
    let text: String, tone: Tone
    init(_ text: String, _ tone: Tone) { (self.text, self.tone) = (text, tone) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true).foregroundStyle(.pane(tone == .plain ? .second : .ink)).lineSpacing(1)
        }
        .font(.second)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String { switch tone { case .plain: "info.circle"; case .good: "checkmark.circle.fill"; case .caution: "questionmark.circle.fill"; case .warning: "exclamationmark.triangle.fill" } }
    private var color: Color { switch tone { case .plain: .pane(.second); case .good, .caution: .pane(.link); case .warning: .pane(.warning) } }
}

/// A warning that must not be overlooked.
struct WarningBox: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
            Text(text).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
        }
        .font(.second).padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.theme(.pausedInk)).background(.theme(.paused), in: .rect(cornerRadius: Theme.Radius.large, style: .continuous))
        .accessibilityElement(children: .combine).accessibilityLabel("Warning: \(text)")
    }
}
