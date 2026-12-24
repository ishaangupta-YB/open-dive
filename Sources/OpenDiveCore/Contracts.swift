import Foundation

/// The desktop as the agent sees it. macOS, the in-memory fake and remote sandboxes all conform.
public protocol DesktopDriver: Sendable {
    /// Reads the current state. Implementations must drop excluded apps and mask secure fields.
    func observe(_ detail: ObservationDetail) async throws -> Snapshot

    /// Posts the action. Must check `Task.isCancelled` before each low-level event and, however it
    /// ends, leave no key or mouse button held down.
    func perform(_ action: Action, in snapshot: Snapshot) async throws

    /// Releases anything held down. Called on every stop, whatever state the driver is in.
    func releaseAll() async
}

public enum ObservationDetail: Sendable {
    /// Accessibility only. Runs several times per action, so it has to be fast.
    case elements
    /// Adds a screenshot for the model.
    case full
}

public enum DriverError: Error, Hashable, Sendable {
    case staleElement(ElementID)
    case noSuchTarget
    case permissionLost(String)
    case appNotFound(String)
    case unsupported(String)
}

/// One thing a model decided, in the order it decided it.
public enum ModelEvent: Sendable, Hashable {
    case text(String)
    /// Sent as soon as the arguments are complete, so the action can run while the rest streams.
    case action(Action)
    /// The model believes the task is complete. The runner decides whether to accept that.
    case finished(summary: String)
    case usage(TokenUsage)
}

public struct TokenUsage: Sendable, Hashable, Codable {
    public var input: Int, cachedInput: Int, output: Int
    public init(input: Int = 0, cachedInput: Int = 0, output: Int = 0) {
        self.input = input
        self.cachedInput = cachedInput
        self.output = output
    }
    public static func + (a: Self, b: Self) -> Self {
        Self(input: a.input + b.input, cachedInput: a.cachedInput + b.cachedInput, output: a.output + b.output)
    }
}

/// What happened, in order. Adapters turn this into provider messages and only ever append to it,
/// which is what keeps provider prompt caches warm.
public enum HistoryItem: Sendable, Hashable {
    case user(String)
    case observation(Snapshot)
    case assistantText(String)
    case result(Action, StepOutcome)
    case note(String)
}

public enum StepOutcome: Sendable, Hashable, Codable {
    /// The screen shows the effect.
    case verified
    /// Posted, but no effect could be seen. Never reported to the model as success.
    case unverified
    case refused(String)
    case failed(String)
}

/// Adapters own coordinate conversion, image sizing, caching and retries for their provider.
public protocol ModelClient: Sendable {
    func next(_ history: [HistoryItem]) -> AsyncThrowingStream<ModelEvent, any Error>
}

/// Asks the person. Must return false when nobody answers.
public protocol Approver: Sendable {
    func approve(_ request: ApprovalRequest) async -> Bool
}

public struct ApprovalRequest: Sendable, Hashable {
    public var action: Action
    public var tier: RiskTier
    public var reason: String
    public var app: AppInfo
    public var targetLabel: String?
}
