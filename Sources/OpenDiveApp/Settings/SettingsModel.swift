import AppKit
import Observation
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import OpenDiveSession
import OpenDiveVoice

@MainActor @Observable final class SettingsModel {
    @ObservationIgnored let app: AppContext
    let desk: ModelDesk
    var page = SettingsPage.general
    var mainPage = MainPage.home
    /// Single windows that are hidden (F-31), until they close. No preference, because a window has no lasting name.
    private(set) var hiddenWindows: [Screens.Window] = []
    private(set) var records: [ActionRecord] = []
    private(set) var grants: [Grant] = []
    private(set) var historyProblem: String?

    init(_ app: AppContext, desk: ModelDesk? = nil) {
        self.app = app
        self.desk = desk ?? ModelDesk(preferences: app.preferences, keys: app.keys)
    }

    var preferences: Preferences {
        get { app.preferences.value }
        set { app.preferences.value = newValue }
    }

    /// Taking the yes back closes the microphone at once.
    var usesVoice: Bool {
        get { preferences.voiceConsent != nil }
        set {
            guard newValue else { return preferences.voiceConsent = nil }
            preferences.agreeToVoice()
            app.voice?.getReady()
        }
    }

    // MARK: A voice from a service

    /// Who understands what they say.
    enum Ears: Hashable { case mac, service, conversation }
    var ears: Ears { preferences.cloudVoice.map { $0.talks != nil ? .conversation : $0.hears != nil ? .service : .mac } ?? .mac }
    var speaksElsewhere: Bool { preferences.cloudVoice?.speaks != nil }

    let gateway = Provider.named(Gateway.provider)!
    /// Without a key nothing goes there, and this Mac does the work.
    var hasVoiceKey: Bool { ((try? app.keys.key(for: gateway)) ?? nil) != nil }
    func saveVoiceKey(_ key: String) throws { try app.keys.save(key, for: gateway) }
    /// Why the last sentence was not understood there.
    var voiceProblem: String? { ears == .mac ? nil : app.voice?.problem }

    /// After they have agreed, or to take that back. The date is that of the last yes.
    func change(ears: Ears? = nil, speaksElsewhere: Bool? = nil) {
        let ears = ears ?? self.ears, speaks = speaksElsewhere ?? self.speaksElsewhere
        preferences.cloudVoice = ears == .mac && !speaks ? nil : .init(provider: gateway.id, hears: ears == .service ? Gateway.hears : nil, talks: ears == .conversation ? Gateway.talks : nil, speaks: speaks ? Gateway.speaks : nil)
    }

    // MARK: Never asking

    /// Asks macOS whether the owner is there. Replaced in tests.
    @ObservationIgnored var prove: @MainActor (_ reason: String) async -> Bool = ApprovalModel.askTheOwner
    private(set) var isProving = false

    /// Only the owner may turn the questions off, so that nobody who walks past can, and no program.
    func neverAskAgain() async {
        guard !isProving, !preferences.neverAsks else { return }
        isProving = true
        defer { isProving = false }
        if await prove("send, pay, install and delete without asking you") { preferences.neverAsks = true }
        await comeBack()
    }
    /// Once the box of macOS is gone, macOS brings up whatever app was in front before us, about 100 ms after the answer.
    /// The owner wants to see what became of the switch, so wait for that and then come forward again.
    private func comeBack() async {
        let box = NSWorkspace.shared.frontmostApplication
        let end = ContinuousClock.now + .seconds(1)
        while box != .current, NSWorkspace.shared.frontmostApplication == box, .now < end { try? await Task.sleep(for: .milliseconds(30)) }
        // That app brings up its window a little after it has become the one in front, Finder later than Safari.
        for pause in [0, 150, 250, 400] {
            try? await Task.sleep(for: .milliseconds(pause))
            app.show(.settings(.control))
        }
    }
    /// Counts from the next step on, also in the middle of a task.
    func askAgain() { preferences.approvals = .important }

    // MARK: Hidden things

    /// False when what was typed is no site.
    func hide(site typed: String) -> Bool {
        guard let site = Screens.site(typed) else { return false }
        preferences.excludedSites.insert(site)
        return true
    }

    func hide(app url: URL) { if let id = Bundle(url: url)?.bundleIdentifier { preferences.excludedApps.insert(id) } }

    func hide(_ window: Screens.Window) { hiddenWindows.append(window); tellAboutWindows() }
    func show(_ window: Screens.Window) { hiddenWindows.removeAll { $0 == window }; tellAboutWindows() }

    private func tellAboutWindows() {
        let ids = Set(hiddenWindows.map(\.id))
        Task { [desktop = app.desktop] in await desktop?.exclude(windows: ids) }
    }

    // MARK: What was done

    func loadHistory() async {
        guard let history = app.history else { return }
        let found = await (history.records(), history.grants())
        (records, grants) = found
    }

    func clearHistory() async {
        do { try await app.history?.clear(); historyProblem = nil } catch { historyProblem = "The history could not be deleted: \(error.localizedDescription)" }
        await loadHistory()
    }

    func revoke(_ grant: Grant) async {
        await app.history?.revoke(grant.id)
        await loadHistory()
    }
}

/// An installed app by its bundle ID, as a person knows it.
@MainActor struct InstalledApp {
    let name: String, icon: NSImage?
    init(_ bundleID: String) {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? bundleID
        icon = url.map { NSWorkspace.shared.icon(forFile: $0.path) }
    }
}
