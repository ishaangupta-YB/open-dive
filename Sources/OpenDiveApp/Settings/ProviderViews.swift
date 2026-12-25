import OpenDiveCore
import OpenDiveModels
import SwiftUI

/// Providers in the order of how much we know about them.
struct ProviderPicker: View {
    let desk: ModelDesk
    var title = "Provider"

    var body: some View {
        Picker(title, selection: Binding(get: { desk.provider.id }, set: { desk.choose(provider: $0) })) {
            group("Tried by us", Provider.all.filter { $0.isVerifiedByUs })
            group("Not verified by us yet", Provider.all.filter { !$0.isVerifiedByUs && !$0.isLocal })
            group("On this Mac, not verified by us yet", Provider.all.filter { $0.isLocal })
        }
    }

    private func group(_ title: String, _ providers: [Provider]) -> some View {
        Section(title) { ForEach(providers, id: \.id) { Text($0.fullName).tag($0.id) } }
    }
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
        if desk.provider.isLocal {
            LabeledContent("Key") { Text("None needed").foregroundStyle(.secondary) }
        } else if case .environment(let name) = desk.origin {
            LabeledContent("Key") { Text("Taken from the environment, \(Text(name).font(.callout.monospaced()))").foregroundStyle(.secondary) }
        } else if desk.origin == .vault, !isReplacing {
            LabeledContent("Key") {
                HStack {
                    Text("In your Keychain").foregroundStyle(.secondary)
                    Button("Replace…") { isReplacing = true }.accessibilityLabel("Replace the key for \(desk.provider.name)")
                    Button("Delete", role: .destructive) { desk.deleteKey() }.accessibilityLabel("Delete the key for \(desk.provider.name)")
                }
            }
        } else {
            LabeledContent("Key") {
                HStack {
                    SecureField("Key", text: $typed, prompt: Text("Paste your \(desk.provider.name) key")).labelsHidden().textFieldStyle(.roundedBorder).frame(minWidth: 180)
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

/// The model by name, or typed in for one we do not know.
struct ModelPicker: View {
    let desk: ModelDesk
    @State private var typed: String?

    var body: some View {
        let known = desk.provider.choices, isKnown = known.contains { $0.id == desk.spec.model }
        if !known.isEmpty {
            Picker("Model", selection: Binding(get: { typed == nil && isKnown ? desk.spec.model : "" }, set: { id in
                typed = id.isEmpty ? desk.spec.model : nil
                if !id.isEmpty { desk.choose(model: id) }
            })) {
                ForEach(known) { Text($0.label).tag($0.id) }
                Divider()
                Text("Another model…").tag("")
            }
        }
        if known.isEmpty || typed != nil || !isKnown {
            TextField("Model name", text: Binding(get: { typed ?? desk.spec.model }, set: { typed = $0 }), prompt: Text(desk.provider.isLocal ? "The name of a model you have installed" : "As \(desk.provider.name) writes it"))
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
                Button(desk.provider.isLocal ? "Test this model" : "Test this key") { desk.test() }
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
        case .keyWorks(let check): Notice("The key works. It was tested with \(ModelChoice(id: ModelSpec(check.spec).model).name), not with this model.", .good)
        case .failed(let problem): Notice(problem, .warning)
        case .untested: Notice("Not tested yet. The test sends one short sentence and a drawn picture, nothing from your screen.", .plain)
        case .unverified: Notice("Not verified by us yet: we had no way to try \(desk.provider.name) directly. Test it before you rely on it.", .caution)
        }
    }

    private func seconds(_ check: KeyCheck) -> String { "\((check.seconds ?? 0).formatted(.number.precision(.fractionLength(1)))) seconds" }
}

/// What the provider says about keeping, training and place, with the pages it says it on (S-33).
struct FactsView: View {
    let provider: Provider

    var body: some View {
        let facts = provider.facts
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 8) {
            row("Kept", facts.retention)
            row("Training", facts.training)
            row("Where", facts.region)
        }
        .font(.callout)
        Text(facts.checked.map { "Read on \($0) on the provider's own pages. They can change." } ?? "Nobody has read the provider's pages for this app yet.").font(.caption).foregroundStyle(.secondary)
    }

    private func row(_ name: String, _ fact: ProviderFacts.Fact) -> some View {
        GridRow {
            Text(name).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
            VStack(alignment: .leading, spacing: 1) {
                Text(fact.text).fixedSize(horizontal: false, vertical: true)
                Link(fact.source.host() ?? "Source", destination: fact.source).font(.caption).accessibilityLabel("Source for \(name): \(fact.source.host() ?? "")")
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
            Text(text).fixedSize(horizontal: false, vertical: true).foregroundStyle(tone == .plain ? .secondary : .primary)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String { switch tone { case .plain: "info.circle"; case .good: "checkmark.circle.fill"; case .caution: "questionmark.circle.fill"; case .warning: "exclamationmark.triangle.fill" } }
    private var color: Color { switch tone { case .plain: .secondary; case .good: .green; case .caution: .orange; case .warning: .orange } }
}

/// A warning that must not be overlooked.
struct WarningBox: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout).padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .combine).accessibilityLabel("Warning: \(text)")
    }
}
