import Foundation

/// An "always allow in this session" the person gave: one app, one kind of action, one set of recipients or one site.
public struct Grant: Sendable, Hashable, Identifiable {
    /// What a grant covers. Exists only for actions that may be remembered at all.
    public struct Scope: Sendable, Hashable {
        public let appID: String, kind: RiskKind
        /// Addresses or phone numbers, never display names: whoever writes to you chooses their own name.
        public let recipients: Set<String>
        public let site: String?
        /// A yes given to a model that is hard to fool does not count for one that is not. The other way round it does.
        public let trust: ModelProfile.Trust

        /// Nil when this must be asked every time. Whoever draws the prompt offers "always allow" only when it is not nil.
        public init?(_ request: ApprovalRequest, trust: ModelProfile.Trust) {
            guard request.risk.tier == .confirm, request.warning == nil else { return nil }
            let details = request.risk.details
            // A file the person did not name could be anything.
            guard !details.contains(where: { $0.name == RiskAssessment.Detail.Name.file && $0.origin != .user }) else { return nil }
            guard !details.contains(where: { $0.name == RiskAssessment.Detail.Name.shownRecipient }) else { return nil }
            var recipients: Set<String> = []
            for recipient in details.filter(\.isRecipient) {
                let addresses = UserWords.emails(in: recipient.value)
                let digits = recipient.value.filter(\.isNumber)
                if !addresses.isEmpty { recipients.formUnion(addresses) }
                else if digits.count >= 7, !recipient.value.contains(where: \.isLetter) { recipients.insert(digits) }
                else { return nil }
            }
            site = details.first { $0.name == RiskAssessment.Detail.Name.site }?.value
            switch request.risk.kind {
            case .send: guard !recipients.isEmpty else { return nil }
            // Not for deleting: one site holds one mail and a whole archive.
            case .upload, .credentials, .terms: guard site != nil else { return nil }
            // Steps that are only unclear: "Next", a button without a name, a page nobody mentioned.
            case .none, .edit, .unknown: break
            default: return nil
            }
            appID = request.app.bundleID
            kind = request.risk.kind
            self.recipients = recipients
            self.trust = trust
        }

        func covers(_ other: Scope) -> Bool {
            appID == other.appID && kind == other.kind && recipients == other.recipients && site == other.site && (trust == .strict || other.trust == .standard)
        }
    }

    public let id: UUID
    public let scope: Scope
    public let appName: String
    public let created: Date
    public internal(set) var lastUsed: Date
}

/// Holds grants in memory only, so a file on disk cannot add one. They end after two hours unused, a day
/// at most, or when the clock runs backwards.
public actor GrantStore {
    public static let idleLimit: TimeInterval = 2 * 3600, ageLimit: TimeInterval = 24 * 3600
    private var held: [Grant] = []
    private let now: @Sendable () -> Date

    public init(now: @escaping @Sendable () -> Date = { Date() }) { self.now = now }

    /// Those still valid, for showing and revoking.
    public var grants: [Grant] {
        let now = now()
        held.removeAll { now < $0.lastUsed || now.timeIntervalSince($0.lastUsed) >= Self.idleLimit || now.timeIntervalSince($0.created) >= Self.ageLimit }
        return held
    }

    public func revoke(_ id: Grant.ID) { held.removeAll { $0.id == id } }
    public func revokeAll() { held = [] }

    func add(_ scope: Grant.Scope, appName: String) {
        held.removeAll { $0.scope == scope }
        held.append(Grant(id: UUID(), scope: scope, appName: appName, created: now(), lastUsed: now()))
    }

    /// Exactly this scope: a grant for Ann covers neither Bob nor Ann and Bob together.
    func use(_ scope: Grant.Scope) -> Bool {
        guard let i = grants.firstIndex(where: { $0.scope.covers(scope) }) else { return false }
        held[i].lastUsed = now()
        return true
    }
}

/// Asks the person, unless a grant already answers, and stops asking somebody who keeps saying no.
/// Make one per task, because the trust in the model belongs to the task.
public actor RememberingApprover: Approver {
    private let base: any Approver
    private let store: GrantStore
    private let trust: ModelProfile.Trust
    private var denials = 0
    public static let maxDenials = 3

    public init(asking base: any Approver, store: GrantStore, trust: ModelProfile.Trust) {
        self.base = base
        self.store = store
        self.trust = trust
    }

    /// Three times no in a row: every request is refused until `personSpoke`. Time to ask what they want instead.
    public var hasGivenUp: Bool { denials >= Self.maxDenials }
    public func personSpoke() { denials = 0 }

    public func approve(_ request: ApprovalRequest) async -> ApprovalAnswer {
        guard !hasGivenUp else { return .denied }
        let scope = Grant.Scope(request, trust: trust)
        if let scope, await store.use(scope) { return .approved(.grant) }
        let answer = await base.approve(request)
        switch answer {
        case .denied:
            // Stopping the task also ends the question; that is no answer to it.
            if !Task.isCancelled { denials += 1 }
        case .approved(_, let remember):
            denials = 0
            if remember, let scope { await store.add(scope, appName: request.app.name) }
        }
        return answer
    }
}
