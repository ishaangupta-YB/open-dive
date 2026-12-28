import Foundation
import OpenDiveCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// What can go wrong with the person's ChatGPT plan, in words they can act on.
public enum PlanProblem: Error, Sendable, Hashable, CustomStringConvertible {
    case declined, answerNotOurs, noPermission, signInAgain, notEligible, cannotReach
    case browserUnavailable, callbackTimedOut, catalogUnavailable, noModels
    /// Seconds until it can be used again, when OpenAI says so.
    case limitReached(after: Double?)
    case refused(String)

    public var description: String {
        switch self {
        case .declined: "you did not allow it at OpenAI, so nothing was connected"
        case .answerNotOurs: "the answer from the browser does not belong to this sign-in. Please try again"
        case .noPermission: "OpenAI signed you in, but did not allow \(Brand.name) to use your plan"
        case .signInAgain: "ChatGPT needs you to sign in again. You can do that in Settings, AI"
        case .notEligible: "OpenAI says that this ChatGPT account cannot be used in other apps. In a company the administrator can allow it"
        case .cannotReach: "OpenAI's sign-in cannot be reached"
        case .browserUnavailable: "the selected browser could not open OpenAI’s sign-in page. Choose another browser and try again"
        case .callbackTimedOut: "the browser didn’t return to \(Brand.name) in time. If it blocked 127.0.0.1, try signing in with another browser"
        case .catalogUnavailable: "couldn’t load the model list for your ChatGPT plan"
        case .noModels: "OpenAI didn’t list any models for this ChatGPT account"
        case .limitReached(let wait):
            "your ChatGPT plan has reached its limit" + (wait.map { ". It goes on in about \(max(1, Int(($0 / 60).rounded(.up)))) minutes" } ?? "") + ". Nothing was charged to a key. You see your usage at chatgpt.com/settings/usage"
        case .refused(let why): why.isEmpty ? "OpenAI refused the sign-in" : "OpenAI refused the sign-in: \(ScreenText.clean(why, limit: 200))"
        }
    }
}

/// One sign-in, from the page that opens in the browser to the answer that comes back to this Mac.
public struct PlanSignIn: Sendable {
    static let scopes = ["openid", "profile", "email", "offline_access", "resource.invoke", ChatGPTAccount.planScope]
    /// Who we are at OpenAI. Until the first sign-in is over we have no name of our own there.
    let client: String
    public let redirect: String
    let state: String, nonce: String, verifier: String, host: String

    /// `port` is where the answer is awaited, on this Mac only.
    init(client: String?, host: String, port: UInt16, random: (Int) -> Data = Self.random) {
        self.client = client ?? "dynamic_agent_client"
        self.host = host
        redirect = "http://127.0.0.1:\(port)/auth/callback"
        (state, nonce, verifier) = (random(24).base64URL, random(24).base64URL, random(48).base64URL)
    }

    static func random(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator() // cryptographically secure on macOS and Linux
        return Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &generator) })
    }

    /// Opened in the person's own browser. We never see what they type there.
    public var page: URL {
        var c = URLComponents(string: ChatGPTAccount.Addresses.openAI.authorize)!
        c.queryItems = [("client_id", client), ("ext_agent_host_id", host), ("response_type", "code"), ("redirect_uri", redirect), ("scope", Self.scopes.joined(separator: " ")),
                        ("resource", ChatGPTAccount.resource), ("state", state), ("nonce", nonce), ("code_challenge", Digest.sha256(Data(verifier.utf8)).base64URL), ("code_challenge_method", "S256")]
            .map { URLQueryItem(name: $0.0, value: $0.1) } + (client == "dynamic_agent_client" ? [URLQueryItem(name: "agent_name_hint", value: Brand.name)] : [])
        return c.url!
    }

    /// Whatever else on this Mac knows the port can send something there. Only an answer with our own random word counts.
    func read(_ answer: URL) throws(PlanProblem) -> (code: String, client: String) {
        let items = URLComponents(url: answer, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { let all = items.filter { $0.name == name }; return all.count == 1 ? all[0].value : nil }
        guard answer.path == "/auth/callback", value("state") == state else { throw .answerNotOurs }
        if let error = value("error") { throw error == "access_denied" ? .declined : .refused(value("error_description") ?? error) }
        let issued = value("client_id") ?? client, isNew = client == "dynamic_agent_client"
        // The first time we get a name of our own. After that another name would be another account.
        guard let code = value("code"), !code.isEmpty, issued != "dynamic_agent_client", isNew || issued == client else { throw .answerNotOurs }
        return (code, issued)
    }
}

/// The person's own ChatGPT plan, used for this app alone (ADR-0004). Its tokens are in the Keychain, and nobody but this actor reads them.
public actor ChatGPTAccount {
    static let resource = "https://api.openai.com/v1", planScope = "chatgpt.tokens.use.direct"
    struct Addresses: Sendable {
        var authorize: String, token: String, revoke: String, issuer: String, keys = "", models = ""
        static let openAI = Addresses(authorize: "https://auth.openai.com/api/accounts/authorize", token: "https://auth.openai.com/api/accounts/oauth/token",
                                      revoke: "https://auth.openai.com/api/accounts/oauth/revoke", issuer: "https://auth.openai.com", keys: "https://auth.openai.com/.well-known/jwks.json",
                                      models: "https://api.openai.com/v1/models")
    }
    /// Kept as one, so that an old and a new token never stand side by side.
    struct Tokens: Codable, Hashable, Sendable { 
        var client: String, access: String, refresh: String, ends: Date
        /// OpenAI's own number for the account, to see that it is still the same one. It says nothing about the person.
        var subject = ""
    }

    private let vault: any KeyVault, addresses: Addresses, http: HTTPStream, now: @Sendable () -> Date
    /// The only host that ever gets a token.
    private let home: String
    private let isSigned: @Sendable (_ token: String, _ keys: JSON) -> Bool
    private var renewal: Task<Tokens, any Error>?
    private static let account = "CHATGPT_PLAN", hostAccount = "CHATGPT_PLAN_HOST"

    public init(vault: any KeyVault) { self.init(vault: vault, addresses: .openAI) }
    init(vault: any KeyVault, addresses: Addresses, http: HTTPStream = .shared, now: @escaping @Sendable () -> Date = { Date() }, isSigned: @escaping @Sendable (String, JSON) -> Bool = TokenSignature.isGood) {
        (self.vault, self.addresses, self.http, self.now, self.isSigned) = (vault, addresses, http, now, isSigned)
        home = addresses.token.hasPrefix("http://127.0.0.1") ? "127.0.0.1" : "api.openai.com"
    }

    // MARK: Signing in

    public var isSignedIn: Bool { (try? tokens()) != nil }

    /// The same Mac keeps the same name at OpenAI. It is random and says nothing about the Mac.
    public func begin(port: UInt16) throws -> PlanSignIn {
        let host: String
        if let known = try vault.read(Self.hostAccount) { host = known } else {
            host = "urn:uuid:\(UUID().uuidString.lowercased())"
            try vault.write(host, for: Self.hostAccount)
        }
        return PlanSignIn(client: try tokens()?.client, host: host, port: port)
    }

    public func finish(_ signIn: PlanSignIn, with answer: URL) async throws {
        let (code, client) = try signIn.read(answer)
        let reply = try await ask(["grant_type": "authorization_code", "client_id": client, "code": code, "code_verifier": signIn.verifier, "redirect_uri": signIn.redirect, "resource": Self.resource])
        let subject = try await check(reply["id_token"]?.string, client: client, nonce: signIn.nonce)
        if let known = try tokens(), !known.subject.isEmpty, known.client == client, known.subject != subject { throw PlanProblem.answerNotOurs }
        // To be signed in is not enough: the use of the plan is a permission of its own.
        guard (reply["scope"]?.string ?? "").split(separator: " ").contains(Substring(Self.planScope)) else { throw PlanProblem.noPermission }
        var tokens = try read(reply, client: client, old: nil)
        tokens.subject = subject
        try Task.checkCancellation()
        try save(tokens)
    }

    /// The ID token has to be signed by OpenAI, for us, for this sign-in, and still good. Gives the number of the account.
    private func check(_ token: String?, client: String, nonce: String) async throws -> String {
        let parts = (token ?? "").split(separator: ".")
        guard parts.count == 3, let claims = Data(base64URL: parts[1]).flatMap(JSON.init(parsing:)) else { throw PlanProblem.answerNotOurs }
        let audience = claims["aud"]?.array?.compactMap(\.string) ?? [claims["aud"]?.string].compactMap(\.self)
        guard claims["iss"]?.string == addresses.issuer, audience.contains(client), claims["nonce"]?.string == nonce, claims["exp"]?.number ?? 0 > now().timeIntervalSince1970,
              let subject = claims["sub"]?.string, !subject.isEmpty else { throw PlanProblem.answerNotOurs }
        let keys: Data
        do { keys = try await http.fetch(addresses.keys).body } catch is CancellationError { throw CancellationError() } catch { throw PlanProblem.cannotReach }
        guard isSigned(String(token ?? ""), JSON(parsing: keys) ?? .null) else { throw PlanProblem.answerNotOurs }
        return subject
    }

    /// Takes the tokens back at OpenAI, and forgets them here in any case.
    public func signOut() async {
        renewal?.cancel()
        renewal = nil
        guard let tokens = try? tokens() else { return }
        try? vault.delete(Self.account)
        _ = try? await http.send(form: ["token": tokens.refresh, "token_type_hint": "refresh_token", "client_id": tokens.client], to: addresses.revoke)
    }

    // MARK: Using it

    /// Good for at least another minute. However many ask at once, it is renewed once: a second renewal with the same token would end both.
    func token() async throws -> String {
        guard let tokens = try tokens() else { throw PlanProblem.signInAgain }
        if tokens.ends.timeIntervalSince(now()) > 60 { return tokens.access }
        let task = renewal ?? Task { try await renew(tokens) }
        renewal = task
        defer { if renewal == task { renewal = nil } }
        return try await task.value.access
    }

    /// What this account may use, in OpenAI's own order.
    public func models() async throws -> [ModelChoice] {
        let token = try await token(), answer: (status: Int, body: Data)
        // The catalog includes instructions for each model and can exceed the size of a token response.
        do {
            answer = try await http.fetch(addresses.models, limit: 4 * 1024 * 1024) { $0.setValue("Bearer \(token)", forHTTPHeaderField: "authorization") }
        } catch is CancellationError { throw CancellationError() } catch { throw PlanProblem.catalogUnavailable }
        guard answer.status == 200 else {
            if case .plan(let problem) = ModelError.from(status: answer.status, body: answer.body, retryAfter: nil, provider: "OpenAI", model: "") { throw problem }
            throw answer.status >= 500 ? PlanProblem.catalogUnavailable : .refused(JSON(parsing: answer.body)?["detail"]?.string ?? "")
        }
        struct Catalog: Decodable {
            struct Entry: Decodable { var slug: String?, display_name: String?, visibility: String? }
            var models: [Entry]
        }
        guard let catalog = try? JSONDecoder().decode(Catalog.self, from: answer.body) else { throw PlanProblem.catalogUnavailable }
        var seen: Set<String> = []
        let choices = catalog.models.compactMap { model -> ModelChoice? in
            guard model.visibility == "list", let slug = model.slug, !slug.isEmpty, seen.insert(slug).inserted else { return nil }
            var choice = ModelChoice(id: slug)
            if let name = model.display_name.map({ ScreenText.clean($0, limit: 60) }), !name.isEmpty { choice.name = name }
            return choice
        }
        guard !choices.isEmpty else { throw PlanProblem.noModels }
        return choices
    }

    /// To OpenAI's public address and to nobody else.
    func attach(to request: inout URLRequest) async throws {
        guard let url = request.url, url.isPrivateTransport, url.host == home else { throw ModelError.insecureAddress(request.url?.host ?? "") }
        do { request.setValue("Bearer \(try await token())", forHTTPHeaderField: "authorization") } catch let problem as PlanProblem { throw ModelError.plan(problem) }
    }

    private func renew(_ old: Tokens) async throws -> Tokens {
        do {
            let new = try read(try await ask(["grant_type": "refresh_token", "client_id": old.client, "refresh_token": old.refresh, "resource": Self.resource]), client: old.client, old: old)
            // They may have signed out while it was on its way.
            guard try tokens() == old else { throw PlanProblem.signInAgain }
            try save(new)
            return new
        } catch PlanProblem.signInAgain {
            if (try? tokens()) == old { try? vault.delete(Self.account) }
            throw PlanProblem.signInAgain
        }
    }

    private func read(_ reply: JSON, client: String, old: Tokens?) throws -> Tokens {
        guard let access = reply["access_token"]?.string, !access.isEmpty, let refresh = reply["refresh_token"]?.string ?? old?.refresh else { throw PlanProblem.refused("the answer had no token") }
        return Tokens(client: client, access: access, refresh: refresh, ends: now().addingTimeInterval(reply["expires_in"]?.number ?? 3_600), subject: old?.subject ?? "")
    }

    private func ask(_ form: [String: String]) async throws -> JSON {
        let answer: (status: Int, body: Data)
        do { answer = try await http.send(form: form, to: addresses.token) } catch is CancellationError { throw CancellationError() } catch { throw PlanProblem.cannotReach }
        let reply = JSON(parsing: answer.body) ?? .null, error = reply["error"]?.string ?? reply["error"]?["code"]?.string ?? ""
        switch answer.status {
        case 200: return reply
        case 500...: throw PlanProblem.cannotReach
        case _ where ["invalid_grant", "invalid_refresh_token", "token_expired", "refresh_token_expired", "refresh_token_invalidated", "refresh_token_reused"].contains(error): throw PlanProblem.signInAgain
        case _ where error == "access_denied": throw PlanProblem.declined
        default: throw PlanProblem.refused(reply["error_description"]?.string ?? error)
        }
    }

    private func tokens() throws -> Tokens? { try vault.read(Self.account).flatMap { try? JSONDecoder().decode(Tokens.self, from: Data($0.utf8)) } }
    private func save(_ tokens: Tokens) throws { try vault.write(String(decoding: JSONEncoder().encode(tokens), as: UTF8.self), for: Self.account) }
}
