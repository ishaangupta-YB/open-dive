import OpenDiveCore
import OpenDiveMac
import OpenDiveVoice
import SwiftUI

/// Speaking and being answered. Everything happens on this Mac until they agree to something else, and that is asked for by itself.
struct VoicePage: View {
    @Bindable var model: SettingsModel
    /// What they are about to agree to.
    @State private var wish: Wish?
    @State private var typed = ""
    @State private var keyProblem: String?
    @State private var hasKey = false
    @State private var engine: String?
    @State private var voices: [SystemVoice] = []
    @FocusState private var isTyping: Bool
    private enum Wish: Hashable { case ears(SettingsModel.Ears), mouth }

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $model.usesVoice) { Explained("Let me speak", model.ears == .mac ? "This Mac turns speech into text. The sound is neither sent nor kept." : "The sound of what you say goes to \(model.gateway.name). It is not kept here.") }
                if model.usesVoice {
                    Choice("Hold to speak", hint: "Speak while you hold it, in any app. A tap listens without it.", selection: $model.preferences.talkKey,
                           [(.globe, "fn (🌐)"), (.rightOption, "Right ⌥"), (.rightCommand, "Right ⌘"), (.shortcut, "A shortcut")])
                    if model.preferences.talkKey == .shortcut { ShortcutRow(store: model.app.preferences, title: "Shortcut for speaking", hint: "Needs ⌃, ⌥ or ⌘.", key: \.talkShortcut) }
                    if let problem = KeyConflict.text(for: model.preferences.talkKey) {
                        Notice(problem, .warning)
                        if KeyConflict.app == nil { Button("Open Keyboard Settings…") { Permissions.open(Permissions.Page.keyboard) } }
                    }
                    Choice("After a tap", hint: "Also for the microphone in the bar and ⌘D.", selection: $model.preferences.keepsListening, [(false, "Listen for one sentence"), (true, "Listen until I turn it off")])
                    Choice("While you speak", hint: "The small sign says whether it listens, thinks or works. A click opens the bar.", selection: $model.preferences.voiceLook, [(.small, "Small sign"), (.bar, "The whole bar"), (.hidden, "Nothing")])
                    if model.preferences.voiceLook == .hidden { Hint("The icon in the menu bar still shows when it listens, and questions still appear.") }
                    if model.preferences.keepsListening { Hint("While it listens without the key, anybody near this Mac can give it instructions. What this Mac itself plays is taken out.") }
                }
            }
            if model.usesVoice {
                Section("Who understands you") {
                    Choice("Speech to text", hint: "With a service this Mac listens along, for “stop” and for when the service fails.",
                           selection: Binding(get: { model.ears }, set: { choose($0) }), [(.mac, "This Mac"), (.service, "A service"), (.conversation, "A conversation")])
                    if let engine { Hint("On this Mac: \(engine).") }
                    if model.ears == .conversation { Hint("A model hears your voice itself and may answer small talk. It can do nothing on this Mac: what you ask for goes through the same steps and questions as always.") }
                    if model.ears != .mac { key }
                    if let problem = model.voiceProblem { Notice("The last sentence was understood on this Mac: \(problem).", .warning) }
                }
            }
            Section("Answers") {
                Choice("Answer aloud", hint: "Important updates are how a task ended, and a step that needs your OK.", selection: $model.preferences.replies, [(.off, "Never"), (.updates, "Important updates"), (.full, "Everything it says")])
                if model.preferences.replies != .off {
                    Choice("Voice", selection: Binding(get: { model.speaksElsewhere }, set: { if $0 { wish = .mouth } else { model.change(speaksElsewhere: false) } }), [(false, "This Mac"), (true, "A service")])
                    if model.speaksElsewhere, model.ears == .mac { key }
                    if !model.speaksElsewhere, !voices.isEmpty {
                        Choice("Which voice", selection: Binding(get: { model.preferences.speakingVoice }, set: { model.preferences.speakingVoice = $0; model.app.voice?.sample($0) }),
                               [(nil, "The best one: \(voices[0].name)")] + voices.map { ($0.id, "\($0.name), \(Locale.current.localizedString(forIdentifier: $0.language) ?? $0.language)") })
                        if SystemVoice.lacksGoodOne(voices, for: SystemVoice.language) {
                            Hint("Only the small voices are on this Mac. Better ones are free: System Settings, Accessibility, Spoken Content, System Voice, Manage Voices. Take one marked Premium or Enhanced.")
                            Button("Open Accessibility Settings…") { Permissions.open(Permissions.Page.voices) }
                        }
                    }
                }
            }
        }
        .onAppear { hasKey = model.hasVoiceKey }
        .task {
            voices = SystemVoice.ranked(SystemVoice.installed, for: SystemVoice.language)
            if model.usesVoice { engine = await model.app.voice?.engine() }
        }
        .alert(title, isPresented: Binding(get: { wish != nil }, set: { if !$0 { wish = nil } }), presenting: wish) { wish in
            Button("Agree") { agree(wish) }
            Button("Cancel", role: .cancel) {}.keyboardShortcut(.defaultAction)
        } message: { Text(message($0)) }
    }

    @ViewBuilder private var key: some View {
        if hasKey { Hint("Costs well under a cent for a sentence, with your key for \(model.gateway.name).") } else {
            LabeledContent {
                HStack {
                    SecureField("Key", text: $typed, prompt: Text("Paste your key").foregroundStyle(.theme(.mutedForeground))).labelsHidden().padding(.horizontal, 10).frame(width: 170).frame(minHeight: 30).onField(isFocused: isTyping)
                        .accessibilityLabel("API key for \(model.gateway.name)").onSubmit(save).focused($isTyping)
                    Button("Save", action: save).disabled(typed.allSatisfy(\.isWhitespace))
                }
            } label: { Explained("Key for \(model.gateway.name)", "Until there is one, this Mac does it.") }
            if let keyProblem { Notice(keyProblem, .warning) }
        }
    }

    private func save() {
        guard !typed.allSatisfy(\.isWhitespace) else { return }
        do { try model.saveVoiceKey(typed); (typed, keyProblem) = ("", nil) } catch { keyProblem = "The key could not be saved: \(error)." }
        hasKey = model.hasVoiceKey
    }

    private func choose(_ ears: SettingsModel.Ears) { if ears == .mac { model.change(ears: .mac) } else if ears != model.ears { wish = .ears(ears) } }
    private func agree(_ wish: Wish) {
        switch wish {
        case .ears(let ears): model.change(ears: ears)
        case .mouth: model.change(speaksElsewhere: true)
        }
    }

    private var title: String { if case .mouth = wish { "Let a service read answers aloud?" } else { "Send your voice to a service?" } }
    private func message(_ wish: Wish) -> String {
        switch wish {
        case .ears(let ears):
            "The sound of what you say, and of whoever else can be heard, goes to \(model.gateway.name), which passes it on to \(ears == .conversation ? "OpenAI" : "Microsoft"). It then no longer stays on this Mac. \(Brand.name) keeps no copy; what they do with it is in their terms."
        case .mouth: "The text of the answers goes to \(model.gateway.name), which passes it on to ElevenLabs. An answer can contain what was on your screen."
        }
    }
}
