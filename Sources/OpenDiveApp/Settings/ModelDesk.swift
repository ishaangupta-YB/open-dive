import AppKit
import Observation
import OpenDiveCore
import OpenDiveMac
import OpenDiveModels

/// The person's choice of provider, key and model, their consent to it, and whether it was seen to work. Setup and settings
/// show the same one. Nothing here can send anything before `agree`.
@MainActor @Observable final class ModelDesk {
    typealias Maker = @Sendable (_ spec: String, _ keys: KeyStore) throws -> any ModelClient

    /// What a person may believe about a provider, from the best news to the worst.
    enum Standing: Hashable {
        case checking
        /// Their own test passed with this very model.
        case works(KeyCheck)
        /// It passed with another model of the same provider.
        case keyWorks(KeyCheck)
        case failed(String)
        /// We use this route ourselves, and they have not tested their key.
        case untested
        /// Nobody has tried it (board #29).
        case unverified
    }

    @ObservationIgnored let preferences: PreferenceStore
    @ObservationIgnored let keys: KeyStore
    @ObservationIgnored private let make: Maker
    /// Kept by provider, without any key.
    private var checks: [String: KeyCheck] { didSet { save() } }
    private(set) var origin: KeyStore.Origin?
    private(set) var isChecking = false
    /// What went wrong with the Keychain, for the person.
    private(set) var problem: String?
    @ObservationIgnored private var running: Task<Void, Never>?
    /// The ChatGPT plan: whether somebody is signed in, whether the browser has the word, and what the account may use.
    private(set) var isSignedIn = false
    private(set) var isSigningIn = false
    private(set) var planModels: [ModelChoice] = []
    /// Once, after the first sign-in: from now on requests count toward the plan.
    var saysPlanIsUsed = false
    @ObservationIgnored private var signingIn: Task<Void, Never>?
    private static let store = "keyChecks"

    init(preferences: PreferenceStore, keys: KeyStore, make: @escaping Maker = { try ModelFactory.client($0, keys: $1) }) {
        self.preferences = preferences
        self.keys = keys
        self.make = make
        checks = preferences.defaults.data(forKey: Self.store).flatMap { try? JSONDecoder().decode([String: KeyCheck].self, from: $0) } ?? [:]
        findKey()
    }

    var spec: ModelSpec { ModelSpec(preferences.value.model) }
    var provider: Provider { Provider.named(spec.provider) ?? Provider.all[0] }
    /// Who gets the screen with this model. The cloud models of a local program are somebody else than the program.
    var receiver: Provider.Receiver { provider.receiver(model: spec.model) }
    var facts: ProviderFacts { provider.facts(model: spec.model) }
    var hasConsent: Bool { preferences.value.allows(provider: receiver.id) }
    /// Local servers need none.
    var hasKey: Bool { provider.isLocal || origin != nil || provider.isPlan && isSignedIn }
    var choices: [ModelChoice] { provider.isPlan && !planModels.isEmpty ? planModels : provider.choices }
    var model: ModelChoice { ModelChoice(id: spec.model) }
    var isOnThisMac: Bool { provider.isOnThisMac(model: spec.model) }
    var warning: String? { provider.warning(model: spec.model) }

    var standing: Standing {
        if isChecking { return .checking }
        guard let check = checks[provider.id], hasKey else { return provider.isVerifiedByUs ? .untested : .unverified }
        if let problem = check.problem { return check.spec == "\(spec)" ? .failed(problem) : provider.isVerifiedByUs ? .untested : .unverified }
        return check.spec == "\(spec)" ? .works(check) : .keyWorks(check)
    }
    var isReady: Bool { switch standing { case .works, .keyWorks: hasKey; default: false } }

    /// Another provider needs a new yes, because the old one named somebody else.
    func choose(provider id: String) {
        guard id != provider.id, let new = Provider.named(id) else { return }
        stop()
        preferences.value.model = "\(ModelSpec(provider: id, model: new.choices.first?.id ?? ""))"
        preferences.value.strongerModel = new.helper(for: new.choices.first?.id ?? "").map { "\(ModelSpec(provider: id, model: $0.id))" }
        problem = nil // it was about the other provider's key
        findKey()
    }

    func choose(model: String) {
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard model != spec.model else { return }
        stop()
        preferences.value.model = "\(ModelSpec(provider: provider.id, model: model))"
        if provider.strongestChoice != nil, provider.helper(for: model) == nil { preferences.value.strongerModel = nil }
    }

    /// Of the same provider only, because consent names one. Nil for never.
    func choose(stronger model: String?) { preferences.value.strongerModel = model.map { "\(ModelSpec(provider: provider.id, model: $0))" } }

    func agree() { preferences.value.consent = .init(provider: receiver.id) }
    func withdraw() {
        stop()
        preferences.value.consent = nil
    }

    /// A key that is there already saves the person the first question.
    func startWhereAKeyIs() {
        guard preferences.value == Preferences(), origin == nil, let found = Provider.all.first(where: { $0.isVerifiedByUs && ((try? keys.origin(for: $0)) ?? nil) != nil }) else { return }
        choose(provider: found.id)
    }

    /// Keeps the key in the Keychain. It is never shown again.
    func save(key: String) {
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        stop()
        attempt { try keys.save(key, for: provider) }
        forgetChecks()
    }

    func deleteKey() {
        stop()
        attempt { try keys.delete(for: provider) }
        forgetChecks()
    }

    /// Of every route that uses this key: Sandbase has four.
    private func forgetChecks() { for other in Provider.all where other.keys == provider.keys { checks[other.id] = nil } }

    /// One small request with nothing from the screen in it. Does nothing without consent.
    func test() {
        guard hasConsent, hasKey, !isChecking, !spec.model.isEmpty else { return }
        let spec = "\(spec)", provider = provider.id
        isChecking = true
        running = Task { [make, keys] in
            let result = try? await KeyCheck.run(spec) { try make(spec, keys) }
            guard !Task.isCancelled else { return }
            isChecking = false
            if let result { checks[provider] = result }
        }
    }

    func stop() {
        running?.cancel()
        running = nil
        isChecking = false
    }

    // MARK: The ChatGPT plan

    func signIn() {
        guard let plan = keys.plan, !isSigningIn else { return }
        (isSigningIn, problem) = (true, nil)
        signingIn = Task {
            do {
                try await plan.signIn()
                isSignedIn = true
                if !preferences.defaults.bool(forKey: "planWasExplained") { saysPlanIsUsed = true; preferences.defaults.set(true, forKey: "planWasExplained") }
                NSApp.activate() // the browser is in front
                await readPlan()
            } catch is CancellationError {} catch { problem = Self.sentence("\(error)") }
            isSigningIn = false
        }
    }
    func cancelSignIn() { signingIn?.cancel() }

    func signOut() {
        stop()
        forgetChecks()
        (isSignedIn, planModels) = (false, [])
        Task { await keys.plan?.signOut() }
    }

    private func readPlan() async {
        guard let plan = keys.plan else { return }
        isSignedIn = await plan.isSignedIn
        guard isSignedIn, planModels.isEmpty else { return }
        do {
            planModels = try await plan.models()
            // What we suggest may not be part of this account.
            if provider.isPlan, let first = planModels.first, !planModels.contains(where: { $0.id == spec.model }) { choose(model: first.id) }
        } catch { problem = Self.sentence("\(error)") }
    }

    private static func sentence(_ s: String) -> String { let s = s.prefix(1).uppercased() + s.dropFirst(); return s.hasSuffix(".") ? s : s + "." }

    private func attempt(_ work: () throws -> Void) {
        do { try work(); problem = nil } catch { problem = "\(error)" }
        findKey()
    }

    private func findKey() {
        if provider.isPlan { Task { await readPlan() } }
        do { origin = try keys.origin(for: provider) } catch { (origin, problem) = (nil, "\(error)") }
    }

    private func save() { if let data = try? JSONEncoder().encode(checks) { preferences.defaults.set(data, forKey: Self.store) } }
}
