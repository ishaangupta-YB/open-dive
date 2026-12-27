import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveVoice

/// What a session is made of. The app, the command line and MCP all fill in this one list, so none of them can
/// forget the policy, the watcher or a limit.
public struct SessionParts: Sendable {
    public var driver: any DesktopDriver
    public var watcher: any PersonWatcher
    public var keys: KeyStore
    /// Asked at the start of every task, so a change counts from the next one on.
    public var preferences: @Sendable () async -> Preferences
    /// Makes the model for `provider:model`, told the person's custom instructions.
    public var model: @Sendable (_ spec: String, _ keys: KeyStore, _ instructions: String) throws -> any ModelClient
    /// Opens the connection to the model's address without saying anything. Called when the person begins to speak.
    public var greet: @Sendable (_ spec: String) async -> Void
    /// What is good to know about an app, by its bundle ID. Nil, as it is in the app, tells the model nothing (P3B-F).
    public var guide: (@Sendable (_ bundleID: String) -> String?)?
    /// The same model with more time to think, asked before the stronger one when a task is stuck. Nil, as it is in the app, asks the stronger one at once (P3B-F).
    public var harder: (@Sendable (_ spec: String, _ keys: KeyStore, _ instructions: String) throws -> any ModelClient)?
    public var ownBundleID: String
    /// Where the session may keep its memory and log. Only the owner can read it. Whoever uses the same folder is
    /// the same session, so everything of ours on one Mac has to be given the same.
    public var folder: URL
    /// Nil where there is no voice, as on the command line.
    public var voice: VoiceParts?

    public init(driver: any DesktopDriver, watcher: any PersonWatcher, keys: KeyStore, preferences: @escaping @Sendable () async -> Preferences,
                model: @escaping @Sendable (String, KeyStore, String) throws -> any ModelClient = { try ModelFactory.client($0, keys: $1, instructions: $2) },
                greet: @escaping @Sendable (String) async -> Void = { await ModelFactory.greet($0) }, ownBundleID: String = Brand.bundleID, folder: URL, voice: VoiceParts? = nil) {
        self.driver = driver
        self.watcher = watcher
        self.keys = keys
        self.preferences = preferences
        self.model = model
        self.greet = greet
        self.ownBundleID = ownBundleID
        self.folder = folder
        self.voice = voice
    }
}

/// How long things take that nobody chooses in settings. Tests are less patient.
struct SessionTiming: Sendable {
    /// After an answer or an instruction the hand is still on the mouse, which is no reason to pause.
    var handLeaves: Duration = .seconds(1)
    /// How long the end of a sentence waits for an app that is being opened because of its beginning.
    var early: Duration = .seconds(5)
    /// How long a name has to stay the same before its app is opened while they still speak.
    var steady: Duration = .milliseconds(300)
    /// A pause this short before the talk key went down was only the hand reaching for it.
    var reach: Duration = .seconds(1)
    /// A question nobody answers for this long is a no.
    var question: Duration = .seconds(900)
    /// How often to see whether the person has gone quiet.
    var quietCheck: Duration = .milliseconds(250)
    /// How long the next step still waits for the final words once a sentence is over.
    var lastWords: Duration = .seconds(2)
    /// How often to see whether something marked has moved.
    var markCheck: Duration = .milliseconds(250)
    /// And how often once it has kept still for `markChecks` looks: a look costs the other app some work too.
    var markCheckAtRest: Duration = .seconds(1), markChecks = 12
    var minute: Duration = .seconds(60)
    var voice = Turn.Timing(), voiceTime = Listener.uptime
    var settle: Duration = RunLimits().settle, settlePoll = RunLimits().settlePoll, rest = RunLimits().rest
}
