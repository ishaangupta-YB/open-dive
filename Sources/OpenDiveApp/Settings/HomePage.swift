import AppKit
import OpenDiveCore
import OpenDiveMac
import SwiftUI

/// What the person sees when they start the app: it runs, this is how to talk to it, and this is missing.
struct HomePage: View {
    let model: SettingsModel
    @State private var copies: [Installation.Copy] = []
    @State private var problem: String?

    var body: some View {
        let app = model.app, p = model.preferences, sign = SignWord(app.session.state)
        PaneForm {
            Section {
                HStack(spacing: 18) {
                    SoftSign(face: sign.face, level: sign.level, isBusy: sign.isBusy, size: 72)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: sign.word).font(.heading).contentTransition(.opacity)
                        Text(verbatim: "It runs, and stays here when you close this window.").font(.second).foregroundStyle(.pane(.second))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 8)
                LabeledContent {
                    if p.voiceConsent == nil { Button("Allow Voice") { model.usesVoice = true } } else { Keys(p.talkKeyName) }
                } label: { Explained("Speak", p.voiceConsent == nil ? "This Mac turns what you say into text. The sound stays here." : "Hold the key, say what you need, let go. A tap listens for one sentence.") }
                LabeledContent { Keys(ShortcutCheck.text(p.shortcut)) } label: { Explained("Type", "Opens the bar over any app.") }
            }
            if !troubles.isEmpty {
                Section("To do") { ForEach(troubles) { trouble in LabeledContent { Button(trouble.button, action: trouble.act) } label: { Explained(trouble.title, trouble.hint) } } }
            }
            if let problem { Section { Notice(problem, .warning) } }
            if p.showsInMenuBar, MenuBarQuestion.isOpen(app) { Section { MenuBarQuestion(app: app) } }
        }
        .task {
            while !Task.isCancelled {
                copies = Installation.copies()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private struct Trouble: Identifiable { let title: String, hint: String, button: String, act: () -> Void; var id: String { title } }
    private var troubles: [Trouble] {
        let app = model.app, p = model.preferences
        var all: [Trouble] = []
        if Installation.isLoose { all.append(.init(title: "Move it to Applications", hint: "It runs from the disk image, where macOS forgets its permissions. An older one there goes to the Trash.", button: "Move") { attempt { try Installation.moveToApplications() } }) }
        if p.consent == nil || Permissions.accessibility == .none || !Permissions.screenRecording { all.append(.init(title: "Finish the setup", hint: "Until then no task can run.", button: "Set Up…") { app.show(.setup) }) }
        if p.voiceConsent != nil, VoiceAccess.microphone == false { all.append(.init(title: "Let it hear you", hint: "macOS keeps the microphone from \(Brand.name).", button: "Permissions…") { app.show(.settings(.privacy)) }) }
        if p.voiceConsent != nil, let text = KeyConflict.text(for: p.talkKey) { all.append(.init(title: "The key for speaking", hint: text, button: "Voice…") { app.show(.settings(.voice)) }) }
        if copies.count > 1 { all.append(.init(title: "\(copies.count) other copies of \(Brand.name)", hint: "macOS may open the wrong one. This one is \(AppVersion.current.text).", button: "Show…") { app.show(.settings(.advanced)) }) }
        else if let copy = copies.first { all.append(.init(title: "Another \(Brand.name) in \(copy.place)", hint: "Version \(copy.version.text). This one is \(AppVersion.current.text).", button: "Move to Trash") { attempt { try Installation.trash(copy); copies = Installation.copies() } }) }
        return all
    }
    private func attempt(_ act: () throws -> Void) { do { try act(); problem = nil } catch { problem = "That did not work: \(error.localizedDescription)" } }
}

/// Whether they see our icon. macOS does not tell an app for certain: icons go missing behind the notch and behind a switch
/// in System Settings, and the window of the icon exists all the same. So nobody claims it, and the person is asked, once.
struct MenuBarQuestion: View {
    let app: AppContext
    @State private var isMissing = false
    private static let key = "menuBarSeen"
    /// Until they say yes, or do without it.
    static func isOpen(_ app: AppContext) -> Bool { !app.preferences.defaults.bool(forKey: key) }
    @State private var isAnswered = false

    var body: some View {
        if isAnswered { Notice("Good. A click on it shows what goes on.", .good) } else {
            LabeledContent {
                HStack {
                    if !isMissing { Button("No") { isMissing = true }.accessibilityLabel("No, I do not see the icon") }
                    Button(isMissing ? "I See It Now" : "Yes") { app.preferences.defaults.set(true, forKey: Self.key); isAnswered = true }.accessibilityLabel(isMissing ? "I see the icon now" : "Yes, I see the icon")
                }
            } label: {
                HStack(spacing: 10) {
                    Image(nsImage: MenuBar.picture(.none, "The icon of \(Brand.name)")).foregroundStyle(.pane(.ink)).padding(5).background(.pane(.group), in: .rect(cornerRadius: Theme.Radius.medium))
                    VStack(alignment: .leading, spacing: 2) { Explained("Do you see this sign at the top right of the screen?", "Among the icons of the menu bar.") }
                }
            }
            if isMissing {
                Hint("Then macOS has no room for it, or does not allow it. Look in System Settings, Menu Bar, whether \(Brand.name) is switched on. If it is, hold ⌘ and drag icons you do not need out of the menu bar.")
                HStack {
                    Button("Open Menu Bar Settings…") { Permissions.open(Permissions.Page.menuBar) }
                    Button("Do Without It") { app.preferences.value.showsInMenuBar = false }.accessibilityHint("The Dock and the shortcut lead to everything")
                }
            }
        }
    }
}

/// A key to press, large enough to be found.
private struct Keys: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(verbatim: text).font(.system(size: 14, weight: .semibold)).foregroundStyle(.pane(.ink)).padding(.horizontal, 12).frame(minWidth: 40, minHeight: 30)
            .background(Color.pane(.group).shadow(.inner(color: .black.opacity(0.14), radius: 1.5, y: -2)), in: .rect(cornerRadius: Theme.Radius.large))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.large).strokeBorder(.pane(.second).opacity(0.5), lineWidth: 1) }.fixedSize()
    }
}

// MARK: Permissions

/// Everything macOS has to allow, why, and what to do about it. It looks again every second while it is open.
struct PermissionSections: View {
    let model: SettingsModel
    @State private var now = Standing()
    @State private var asked: Set<Permissions.Pane> = []

    @MainActor private struct Standing: @MainActor Equatable {
        var control = Permissions.accessibility, screen = Permissions.screenRecording, microphone = VoiceAccess.microphone, speech = VoiceAccess.speech, globe = KeyConflict.globe, isFree = KeyConflict.isGlobeFree, app = KeyConflict.app
    }

    var body: some View {
            Section("Needed for every task") {
                row(.control, "Accessibility", "To read the names of buttons and to click and type for you.", now.control != .none, partly: now.control == .full || now.control == .none ? nil : "macOS allows only chosen apps. Clicks in the others do nothing.")
                row(.screen, "Screen Recording", "To see what is on the screen while a task runs. Never in between.", now.screen)
            }
            Section("Needed to speak") {
                row(.microphone, "Microphone", model.usesVoice ? "Open only while you hold the key, or after a tap." : "Only asked for once you allow voice.", now.microphone == true)
                if VoiceAccess.needsSpeech { row(.speech, "Speech Recognition", "To turn what you say into text on this Mac.", now.speech == true) }
                if model.preferences.talkKey == .globe {
                    LabeledContent { if now.isFree { Allowed(text: "Free") } else { Button("Open Keyboard Settings…") { Permissions.open(Permissions.Page.keyboard) } } } label: {
                        Explained("The fn key 🌐", now.globe.map { "macOS also \($0) when you tap it. Set “Press 🌐 key to” to “Do Nothing”." } ?? (now.isFree ? "A tap on it does nothing else." : "If a tap also shows emoji or changes the keyboard, set “Press 🌐 key to” to “Do Nothing”."))
                    }
                }
                if let app = now.app { Notice("\(app) is running. If it uses the same key, both hear you.", .caution) }
            }
            Section {
                Hint("A switch that is on and does nothing belongs to an older build. Select \(Brand.name) in that list, remove it with the minus, and allow it again.")
            }
            .task { for await _ in Permissions.changes() { let new = Standing(); if new != now { now = new } } }
    }

    private func row(_ pane: Permissions.Pane, _ name: String, _ why: String, _ isAllowed: Bool, partly: String? = nil) -> some View {
        LabeledContent {
            if isAllowed, partly == nil { Allowed() } else {
                // macOS asks once. After that only the switch in its settings helps.
                Button(asked.contains(pane) || isAllowed ? "Open System Settings…" : "Allow…") {
                    if asked.contains(pane) || isAllowed || pane == .microphone && now.microphone == false || pane == .speech && now.speech == false { Permissions.open(pane) } else { Permissions.ask(for: pane) }
                    asked.insert(pane)
                }
                .accessibilityLabel("Allow \(name)")
            }
        } label: { Explained(name, partly ?? (asked.contains(pane) && !isAllowed ? pane == .screen ? "Turn on \(Brand.name) in the upper list. macOS may want to quit and reopen it." : "Turn on \(Brand.name) in the list. It counts at once." : why)) }
    }
}

private struct Allowed: View {
    var text = "Allowed"
    var body: some View { Label(text, systemImage: "checkmark.circle.fill").font(.second).foregroundStyle(.pane(.link)) }
}

// MARK: About

struct AboutSections: View {
    @State private var copies: [Installation.Copy] = []
    private static let author = "ishaangupta1201"

    var body: some View {
        let version = AppVersion.current
            Section("About") {
                HStack(spacing: 18) {
                    AppMark(size: 72).shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: Brand.name).font(.title)
                        Text(verbatim: "Version \(version.text)").font(.words).textSelection(.enabled)
                        if !version.commit.isEmpty { Text(verbatim: "Commit \(version.commit)").font(.small).foregroundStyle(.pane(.second)).textSelection(.enabled) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 8)
                LabeledContent { Link("LinkedIn", destination: URL(string: "https://www.linkedin.com/in/\(Self.author)")!).asLink() } label: { Text(verbatim: "Developed by \(Self.author)") }
            }
            Section("On this Mac") {
                if copies.isEmpty { Notice("This is the only copy of \(Brand.name).", .good) }
                ForEach(copies) { copy in LabeledContent { Button("Move to Trash") { try? Installation.trash(copy); copies = Installation.copies() } } label: { Explained("Version \(copy.version.text)", "In \(copy.place)") } }
                Hint("Only one runs at a time. A newer one takes over from an older one.")
            }
            .task { copies = Installation.copies() }
    }
}
