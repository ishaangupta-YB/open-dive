import Foundation
import Observation

/// What the person has chosen. Holds no keys: those are in the Keychain.
public struct Preferences: Sendable, Hashable, Codable {
    /// What they agreed to on the first run. It names who receives the screen, so another provider needs a new yes.
    public struct Consent: Sendable, Hashable, Codable {
        /// `Provider.id`.
        public var provider: String
        public var date: Date
        public init(provider: String, date: Date = Date()) { self.provider = provider; self.date = date }
    }

    /// How fast the pointer moves and text appears. Does not change the model.
    public enum Pace: String, Sendable, Hashable, Codable, CaseIterable { case deliberate, balanced, fast }
    /// What happens when the person has taken over and then goes quiet.
    public enum Resume: String, Sendable, Hashable, Codable, CaseIterable { case automatic, ask }
    public enum BarPlace: String, Sendable, Hashable, Codable, CaseIterable { case left, center, right }

    /// What is said aloud (F-44). Updates are how a task ended, and a step that needs the person.
    public enum Replies: String, Sendable, Hashable, Codable, CaseIterable { case off, updates, full }

    /// Speech that leaves this Mac, and to whom . They agreed to exactly this provider.
    public struct CloudVoice: Sendable, Hashable, Codable {
        /// `Provider.id`.
        public var provider: String
        public var date: Date
        /// The model that writes down what they say. Nil: this Mac does.
        public var hears: String?
        /// Or one that listens and answers itself, and hands on what is to be done.
        public var talks: String?
        /// The model that reads replies aloud. Nil: this Mac does.
        public var speaks: String?
        public init(provider: String, date: Date = Date(), hears: String? = nil, talks: String? = nil, speaks: String? = nil) {
            (self.provider, self.date, self.hears, self.talks, self.speaks) = (provider, date, hears, talks, speaks)
        }
    }

    /// How much is asked before a step. What is never done stays so in all of them, and a warning of the AI service is always asked about.
    public enum Approvals: String, Sendable, Hashable, Codable, CaseIterable {
        /// Every step that is risky, or of which nobody can say what it does.
        case everything
        /// Only what sends, pays, deletes, installs, shares, uploads, signs or opens an account. The rest just happens.
        case important
        /// Nothing: it works on its own. Turned on by the person only, with Touch ID or their password.
        case never
    }

    /// What is held to speak. macOS reports the first three only as modifiers going down and up, so they are no `Shortcut`.
    public enum TalkKey: String, Sendable, Hashable, Codable, CaseIterable { case globe, rightOption, rightCommand, shortcut }
    /// Where the agent's words stand. Never beside the pointer: there they cover what it works on.
    public enum ReplyPlace: String, Sendable, Hashable, Codable, CaseIterable { case bottomRight, bottomLeft, hidden }
    /// What is shown while somebody speaks and while a spoken task runs: a small sign with the state, the whole bar, or nothing.
    public enum VoiceLook: String, Sendable, Hashable, Codable, CaseIterable { case small, bar, hidden }

    /// Light or dark, whatever the Mac does, or the same as the Mac.
    public enum Appearance: String, Sendable, Hashable, Codable, CaseIterable { case system, light, dark }

    public struct Shortcut: Sendable, Hashable, Codable {
        public var key: Key, modifiers: Modifiers
        public init(key: Key, modifiers: Modifiers) { self.key = key; self.modifiers = modifiers }
    }

    public var consent: Consent?
    /// When they agreed that the microphone may be used. The first yes was about the screen and did not cover sound.
    public var voiceConsent: Date?
    /// Hold to speak, from any app.
    public var talkKey = TalkKey.globe
    /// Counts when `talkKey` is `shortcut`.
    public var talkShortcut = Shortcut(key: .space, modifiers: .option)
    /// After a tap on that key, or on the microphone, it listens until it is told to stop. Otherwise for one sentence.
    public var keepsListening = false
    public var replies = Replies.off
    /// The voice of this Mac that reads replies aloud, as macOS names it. Nil: the best one that is installed.
    public var speakingVoice: String?
    /// Nil as long as they have not agreed that sound may leave this Mac.
    public var cloudVoice: CloudVoice?
    /// `provider:model`, as `ModelFactory` reads it.
    public var model = "openrouter:anthropic/claude-haiku-5.5"
    /// Takes over when the first one fails twice. Nil means never.
    public var strongerModel: String? = "openrouter:anthropic/claude-opus-5.6"
    /// Added to every task, in the person's own words.
    public var instructions = ""
    public var pace = Pace.balanced
    public var resume = Resume.ask
    public var shortcut = Shortcut(key: .space, modifiers: .control)
    public var barPlace = BarPlace.center
    public var replyPlace = ReplyPlace.bottomRight
    public var voiceLook = VoiceLook.small
    public var appearance = Appearance.system
    /// The icon at the top right. Everything can be reached without it: the Dock, the shortcut, and opening the app again.
    public var showsInMenuBar = true
    /// Bundle IDs, on top of the ones that are never read.
    public var excludedApps: Set<String> = []
    /// Hosts such as "bank.example". Their subdomains count too.
    public var excludedSites: Set<String> = []
    public var hidesPrivateBrowsing = true
    public var approvals = Approvals.important
    /// The last of the three.
    public var neverAsks: Bool {
        get { approvals == .never }
        set { if newValue != neverAsks { approvals = newValue ? .never : .important } }
    }
    /// The name of the display to work on. Nil means wherever the window in front is.
    public var display: String?
    public var maxSteps = 40
    public var maxMinutes = 10
    public var maxTaskDollars: Double? = 0.50
    public var maxSessionDollars: Double? = 5
    /// Days until the action log deletes itself. Zero keeps none.
    public var logDays = 30
    /// Pictures and prompts on disk, for finding bugs. Off unless the person turns it on, and shown while it is on.
    public var recordsForDebugging = false

    public init() {}

    /// Whether what is on the screen may be read and sent to this provider at all.
    public func allows(provider: String) -> Bool { consent?.provider == provider }

    /// Yes to the microphone, which is a yes to this Mac's own ears and to nobody else's.
    public mutating func agreeToVoice(at date: Date = Date()) {
        voiceConsent = date
        cloudVoice?.hears = nil
        cloudVoice?.talks = nil
        if cloudVoice?.speaks == nil { cloudVoice = nil }
    }

    /// Anything a newer or older version did not write keeps its default, so an update never loses the rest.
    public init(from decoder: any Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, into value: inout T) { if let found = try? c.decodeIfPresent(T.self, forKey: key) { value = found } }
        /// Here "none" was a choice, and is not the same as "never written".
        func readOptional<T: Decodable>(_ key: CodingKeys, into value: inout T?) {
            if (try? c.decodeNil(forKey: key)) == true { value = nil } else if let found = try? c.decode(T.self, forKey: key) { value = found }
        }
        readOptional(.consent, into: &consent)
        readOptional(.voiceConsent, into: &voiceConsent)
        read(.talkKey, into: &talkKey)
        read(.talkShortcut, into: &talkShortcut)
        read(.keepsListening, into: &keepsListening)
        // Until December 2026 this was a yes or a no.
        if (try? c.decodeIfPresent(Bool.self, forKey: .speaksReplies)) == true { replies = .updates }
        read(.replies, into: &replies)
        readOptional(.speakingVoice, into: &speakingVoice)
        readOptional(.cloudVoice, into: &cloudVoice)
        read(.model, into: &model)
        readOptional(.strongerModel, into: &strongerModel)
        read(.instructions, into: &instructions)
        read(.pace, into: &pace)
        read(.resume, into: &resume)
        read(.shortcut, into: &shortcut)
        read(.barPlace, into: &barPlace)
        read(.replyPlace, into: &replyPlace)
        read(.voiceLook, into: &voiceLook)
        read(.appearance, into: &appearance)
        read(.showsInMenuBar, into: &showsInMenuBar)
        read(.excludedApps, into: &excludedApps)
        read(.excludedSites, into: &excludedSites)
        read(.hidesPrivateBrowsing, into: &hidesPrivateBrowsing)
        // Before there were three, it was yes or no.
        read(.neverAsks, into: &neverAsks)
        read(.approvals, into: &approvals)
        readOptional(.display, into: &display)
        read(.maxSteps, into: &maxSteps)
        read(.maxMinutes, into: &maxMinutes)
        readOptional(.maxTaskDollars, into: &maxTaskDollars)
        readOptional(.maxSessionDollars, into: &maxSessionDollars)
        read(.logDays, into: &logDays)
        read(.recordsForDebugging, into: &recordsForDebugging)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(consent, forKey: .consent)
        try c.encode(voiceConsent, forKey: .voiceConsent)
        try c.encode(talkKey, forKey: .talkKey)
        try c.encode(talkShortcut, forKey: .talkShortcut)
        try c.encode(keepsListening, forKey: .keepsListening)
        try c.encode(replies, forKey: .replies)
        try c.encode(speakingVoice, forKey: .speakingVoice)
        try c.encode(cloudVoice, forKey: .cloudVoice)
        try c.encode(model, forKey: .model)
        try c.encode(strongerModel, forKey: .strongerModel)
        try c.encode(instructions, forKey: .instructions)
        try c.encode(pace, forKey: .pace)
        try c.encode(resume, forKey: .resume)
        try c.encode(shortcut, forKey: .shortcut)
        try c.encode(barPlace, forKey: .barPlace)
        try c.encode(replyPlace, forKey: .replyPlace)
        try c.encode(voiceLook, forKey: .voiceLook)
        try c.encode(appearance, forKey: .appearance)
        try c.encode(showsInMenuBar, forKey: .showsInMenuBar)
        try c.encode(excludedApps, forKey: .excludedApps)
        try c.encode(excludedSites, forKey: .excludedSites)
        try c.encode(hidesPrivateBrowsing, forKey: .hidesPrivateBrowsing)
        try c.encode(approvals, forKey: .approvals)
        try c.encode(display, forKey: .display)
        try c.encode(maxSteps, forKey: .maxSteps)
        try c.encode(maxMinutes, forKey: .maxMinutes)
        try c.encode(maxTaskDollars, forKey: .maxTaskDollars)
        try c.encode(maxSessionDollars, forKey: .maxSessionDollars)
        try c.encode(logDays, forKey: .logDays)
        try c.encode(recordsForDebugging, forKey: .recordsForDebugging)
    }

    private enum CodingKeys: String, CodingKey {
        case consent, voiceConsent, talkKey, talkShortcut, keepsListening, speaksReplies, replies, speakingVoice, cloudVoice, model, strongerModel, instructions, pace, resume, shortcut, barPlace, replyPlace, voiceLook, appearance, showsInMenuBar, excludedApps, excludedSites, hidesPrivateBrowsing, neverAsks, approvals, display
        case maxSteps, maxMinutes, maxTaskDollars, maxSessionDollars, logDays, recordsForDebugging
    }
}

/// The preferences as windows edit them. Every change is saved at once.
@MainActor @Observable public final class PreferenceStore {
    public var value: Preferences { didSet { if value != oldValue { save() } } }
    /// Parts of the app may keep small records of their own here, never a key.
    @ObservationIgnored public let defaults: UserDefaults
    private static let key = "preferences"

    public init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        value = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) } ?? Preferences()
    }

    private func save() { if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: Self.key) } }
}
