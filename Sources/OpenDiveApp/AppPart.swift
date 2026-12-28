import AppKit
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels
import OpenDiveSession

/// What every part of the app gets. Made once, in AppMain.swift.
@MainActor final class AppContext {
    let session: Session
    let preferences: PreferenceStore
    let keys: KeyStore
    /// Nil in tests that only draw windows.
    let desktop: MacDesktop?
    /// The action log and the "always allow" answers, for the settings.
    let history: (any ActionHistory)?
    /// To say why a service did not understand something. Nil in tests.
    let voice: MacVoice?
    private(set) var parts: [any AppPart] = []

    init(session: Session, preferences: PreferenceStore, keys: KeyStore, desktop: MacDesktop? = nil, history: (any ActionHistory)? = nil, voice: MacVoice? = nil) {
        self.session = session
        self.preferences = preferences
        self.keys = keys
        self.desktop = desktop
        self.history = history
        self.voice = voice
    }

    /// Makes and launches the parts, in the order of `appParts`.
    func launch(_ types: [any AppPart.Type] = appParts) {
        Appearance.follow(preferences) // before there is a window
        parts = types.map { $0.init(self) }
        for part in parts { part.launch() }
    }

    /// How one part opens another without knowing it: the bar's gear asks for settings, a missing permission for setup.
    func show(_ place: AppPlace) { for part in parts where part.show(place) { return } }
}

enum AppPlace: Hashable, Sendable {
    case bar
    /// The first run, or whichever of its steps is still missing.
    case setup
    /// The window that opens when the app is started or its icon clicked.
    case main(MainPage = .home)
    case settings(SettingsPage = .general)
}

/// `home` says whether the app runs, how to talk to it and what is missing.
enum MainPage: String, CaseIterable, Sendable { case home, history }
enum SettingsPage: String, CaseIterable, Sendable { case general, model, voice, control, privacy, advanced }

/// One area of the app with its windows. The list below is the only place where they are registered.
@MainActor protocol AppPart: AnyObject {
    init(_ app: AppContext)
    /// After the app has started. Opens nothing the person did not ask for, except on the first run.
    func launch()
    /// True when the place belongs to this part and is now on screen.
    func show(_ place: AppPlace) -> Bool
}

/// Setup comes before the bar, because until the person has agreed nothing may look at the screen.
@MainActor let appParts: [any AppPart.Type] = [OnboardingPart.self, SettingsPart.self, OverlayPart.self, BarPart.self]
