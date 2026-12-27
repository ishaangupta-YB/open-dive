import Foundation

/// The desktop as the agent sees it. macOS, the in-memory fake and remote sandboxes all conform, and
/// all of them must pass `DriverConformance` in OpenDiveTestKit.
public protocol DesktopDriver: Sendable {
    /// Reads the current state. Implementations must drop excluded apps and mask secure fields.
    func observe(_ detail: ObservationDetail) async throws -> Snapshot

    /// The agent's pointer on the overlay has set off for this place. Returns when it is there, so that the person sees where
    /// something will happen before it does. Changes nothing, and comes before the last look at the target: whatever moves
    /// meanwhile is noticed.
    func approach(_ place: Rect<ScreenSpace>) async throws

    /// Posts the action. Must check `Task.isCancelled` and that the target is still the one in `snapshot`
    /// before each low-level event and, however it ends, leave no key or mouse button held down.
    /// Throws `targetChanged` rather than letting an event land on something else.
    func perform(_ action: Action, in snapshot: Snapshot) async throws

    /// Releases anything held down, and is a barrier: once it returns, no `perform` that started before it
    /// posts another event, cancelled or not. Called on every stop, whatever state the driver is in, so
    /// it must not wait for a stuck app.
    func releaseAll() async

    /// A coarse picture of the window in front, for noticing effects that accessibility does not
    /// report. Nil when unavailable, including whenever a screenshot would be withheld.
    func fingerprint() async throws -> Fingerprint?

    /// Cuts the controls without a name out of the snapshot's own picture. Asked for after the elements have their numbers.
    func signs(in snapshot: Snapshot) async -> SignSheet?

    /// Takes what concerns it from the person's choices: what must stay hidden, which display, how fast to move.
    /// Called before each task and whenever they change. Until the first call nothing extra is hidden.
    func apply(_ preferences: Preferences) async
}

extension DesktopDriver {
    public func apply(_ preferences: Preferences) async {}
    public func approach(_ place: Rect<ScreenSpace>) async throws {}
    public func fingerprint() async throws -> Fingerprint? { nil }
    public func signs(in snapshot: Snapshot) async -> SignSheet? { nil }
}

public enum ObservationDetail: Sendable, Hashable {
    /// Accessibility only. Runs several times per action, so it has to be fast.
    case elements
    /// Adds a screenshot for the model, no larger than the limits.
    case full(ImageLimits = .standard)
}

/// The largest image a model accepts. Drivers scale down to it and never enlarge.
public struct ImageLimits: Sendable, Hashable, Codable {
    public var maxLongEdge: Double, maxPixels: Double
    public init(maxLongEdge: Double, maxPixels: Double) { self.maxLongEdge = maxLongEdge; self.maxPixels = maxPixels }
    public static let standard = ImageLimits(maxLongEdge: 1568, maxPixels: 1_150_000)
}

public enum DriverError: Error, Hashable, Sendable {
    case staleElement(ElementID)
    case noSuchTarget
    /// Something else is there now, and nothing at all was posted.
    case targetChanged(String)
    /// Stopped after part of it was already posted, such as half a text. The model is told so, never that it was not done.
    case partlyDone(String)
    /// Ends the task: without the permission nothing the agent sees or does can be trusted.
    case permissionLost(String)
    /// Scoped access (macOS 27.3): the person has not allowed control of this app.
    case appNotAllowed(String)
    case appNotFound(String)
    case secureInputActive
    case unsupported(String)
}

extension DriverError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .staleElement(let id): "\(id) is from an older screen"
        case .noSuchTarget: "there is nothing to act on at that target"
        case .targetChanged(let what): "the target changed before the action: \(what)"
        case .partlyDone(let why): "stopped partway: \(why)"
        case .permissionLost(let name): "the \(name) permission is missing"
        case .appNotAllowed(let app): "control of \(app) has not been allowed"
        case .appNotFound(let name): "no app named \(name) was found"
        case .secureInputActive: "a password field is active"
        case .unsupported(let what): what
        }
    }
}

// MARK: Model

/// One thing a model decided, in the order it decided it.
public enum ModelEvent: Sendable, Hashable {
    case text(String)
    /// Sent as soon as the arguments are complete, so the action can run while the rest streams.
    /// `warning` is the provider's own safety flag. It forces a confirmation and is shown to the person.
    case action(Action, warning: String? = nil)
    /// The model asked to see the screen again before deciding.
    case look
    /// The model wants to show the person something. Drawn by the overlay; nothing on the desktop changes.
    case show(Drawing)
    /// The model asked for something that cannot be done: bad arguments, a point outside the image, an
    /// unknown tool. Ends the turn. The adapter explains it to the model when it replays the turn.
    case rejected(String)
    /// The model believes the task is complete. The runner decides whether to accept that.
    case finished(summary: String)
    /// Adds to the total. Send the input part as soon as it is known: a turn may be cut off, and is still billed.
    case usage(TokenUsage)
    /// The provider's own form of the reply so far, complete up to the events already sent. Each one
    /// replaces the last. Send it before the action it contains, so an interrupted turn can be replayed.
    case turn(ProviderTurn)
}

/// An error of a model that says whether another one could do better.
public protocol ModelFailure: Error {
    var mayWorkElsewhere: Bool { get }
}

/// A model reply exactly as the provider wrote it, including call IDs and signed reasoning that must be
/// sent back unchanged. Opaque to everything but the adapter that made it.
public struct ProviderTurn: Sendable, Hashable, Codable {
    /// Which wire format and model wrote it. Any other adapter ignores the payload.
    public var format: String
    public var payload: Data
    public init(format: String, payload: Data) { self.format = format; self.payload = payload }
}

public struct TokenUsage: Sendable, Hashable, Codable {
    /// `input` is everything sent, including the parts read from or written to the provider's cache.
    public var input: Int, cachedInput: Int, cacheWrite: Int, output: Int
    /// Nil when the price is unknown. Never reported as zero.
    public var dollars: Double?
    public init(input: Int = 0, cachedInput: Int = 0, cacheWrite: Int = 0, output: Int = 0, dollars: Double? = 0) {
        self.input = input
        self.cachedInput = cachedInput
        self.cacheWrite = cacheWrite
        self.output = output
        self.dollars = dollars
    }
    public static func + (a: Self, b: Self) -> Self {
        Self(input: a.input + b.input, cachedInput: a.cachedInput + b.cachedInput, cacheWrite: a.cacheWrite + b.cacheWrite,
             output: a.output + b.output, dollars: a.dollars.flatMap { x in b.dollars.map { x + $0 } })
    }
}

/// What happened, in order. Adapters are a pure function from this to a provider request, and it only
/// ever grows, which keeps provider prompt caches warm and lets a task outlive a dropped connection.
///
/// A turn is: `observation`, then `modelTurn` if the adapter sent one, then `assistantText` and `result`
/// in the order they happened, then notes. Results match the turn's actions by position; an action
/// without a result was not attempted.
public enum HistoryItem: Sendable, Hashable {
    case user(String)
    case observation(Snapshot)
    case modelTurn(ProviderTurn)
    case assistantText(String)
    case result(Action, StepOutcome)
    case note(String)
}

public enum StepOutcome: Sendable, Hashable, Codable {
    /// The screen shows the effect.
    case verified
    /// Posted, and something is different now. What it hit and what changed tells the model whether it was the right thing.
    case changed(Effect)
    /// Posted, but no effect could be seen. Never reported to the model as success.
    case unverified
    /// Cut off partway by a stop, a correction or the person. Some of it may have happened.
    case interrupted
    case refused(String)
    case failed(String)
}

public struct ModelProfile: Sendable, Hashable {
    public enum Trust: Sendable, Hashable, Codable {
        /// A large hosted model with published injection resistance.
        case standard
        /// Local and unknown models. Every send, delete and upload is confirmed, with no "always allow".
        case strict
    }
    public var id: String
    public var trust: Trust
    public var imageLimits: ImageLimits
    public init(id: String, trust: Trust = .strict, imageLimits: ImageLimits = .standard) {
        self.id = id
        self.trust = trust
        self.imageLimits = imageLimits
    }
}

/// Adapters own coordinate conversion, caching and retries for their provider, and keep no task state.
public protocol ModelClient: Sendable {
    var profile: ModelProfile { get }
    func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error>
}

// MARK: Approval

/// Asks the person. Must answer `denied` when nobody does.
public protocol Approver: Sendable {
    func approve(_ request: ApprovalRequest) async -> ApprovalAnswer
}

public enum ApprovalAnswer: Sendable, Hashable {
    case denied
    case approved(ApprovalMethod, remember: Bool = false)
}

/// How the person said yes. For the physical tier the runner accepts only `click`, `touchID` and `standing`.
public enum ApprovalMethod: String, Sendable, Hashable, Codable {
    case voice, keyboard
    /// A click from hardware. Synthetic events must be ignored by whoever reports this.
    case click
    case touchID
    /// An earlier "always allow" that still applies.
    case grant
    /// They chose in Settings not to be asked about such a step (`Preferences.approvals`). Only the session may say this, after reading that choice.
    case standing
}

public struct ApprovalRequest: Sendable, Hashable {
    public var action: Action
    public var risk: RiskAssessment
    public var app: AppInfo
    public var targetLabel: String?
    /// The model provider's own safety flag. A grant never covers a flagged action.
    public var warning: String?
    public init(action: Action, risk: RiskAssessment, app: AppInfo, targetLabel: String? = nil, warning: String? = nil) {
        self.action = action
        self.risk = risk
        self.app = app
        self.targetLabel = targetLabel
        self.warning = warning
    }
}
