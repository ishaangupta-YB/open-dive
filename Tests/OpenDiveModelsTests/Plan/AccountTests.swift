import Foundation
import OpenDiveCore
import Synchronization
import Testing
@testable import OpenDiveModels

/// Signing in to a pretended OpenAI.
@Suite(.timeLimit(.minutes(1))) struct AccountTests {
    final class Vault: KeyVault {
        let items = Mutex<[String: String]>([:])
        func read(_ account: String) -> String? { items.withLock { $0[account] } }
        func write(_ value: String, for account: String) { items.withLock { $0[account] = value } }
        func delete(_ account: String) { items.withLock { $0[account] = nil } }
        var text: String { items.withLock { "\($0)" } }
    }

    static let noon = Date(timeIntervalSince1970: 1_800_000_000), permission = "openid \(ChatGPTAccount.planScope)"
    static func json(_ value: JSON, status: Int = 200) -> MiniServer.Reply { .init(status: status, steps: [.send(value.data)]) }
    static func tokens(_ n: Int, scope: String = permission, id: String? = nil) -> JSON {
        var all: JSON = ["access_token": "access-\(JSON.int(n).int!)", "refresh_token": "refresh-\(JSON.int(n).int!)", "expires_in": 3600, "scope": .string(scope)]
        if let id { all["id_token"] = .string(id) }
        return all
    }
    static func idToken(_ signIn: PlanSignIn, audience: String = "oaiapp_1", nonce: String? = nil, ends: Double = 1_800_000_600, subject: String = "user-1") -> String {
        let claims: JSON = ["sub": .string(subject), "iss": "https://issuer", "aud": .string(audience), "nonce": .string(nonce ?? signIn.nonce), "exp": .double(ends)]
        return ["{}".data(using: .utf8)!, claims.data, Data("signature".utf8)].map(\.base64URL).joined(separator: ".")
    }
    static func account(_ server: MiniServer, _ vault: Vault, now: Date = noon) -> ChatGPTAccount {
        let at = "http://127.0.0.1:\(server.port)"
        return ChatGPTAccount(vault: vault, addresses: .init(authorize: at, token: at + "/token", revoke: at + "/revoke", issuer: "https://issuer", keys: at + "/keys", models: at + "/models"), http: HTTPStream(), now: { now }, isSigned: { _, keys in keys["access_token"] != nil })
    }
    static func answer(_ signIn: PlanSignIn, state: String? = nil, _ more: String = "&code=c&client_id=oaiapp_1") -> URL { URL(string: "\(signIn.redirect)?state=\(state ?? signIn.state)\(more)")! }
    static func form(_ request: MiniServer.Request) -> [String: String] {
        Dictionary(uniqueKeysWithValues: String(decoding: request.body, as: UTF8.self).split(separator: "&").map { let p = $0.split(separator: "=", omittingEmptySubsequences: false); return (String(p[0]), String(p[1]).removingPercentEncoding!) })
    }

    @Test func ourOwnDigestIsTheOneInTheStandard() {
        func hex(_ s: String) -> String { Digest.written(Data(s.utf8)).map { String(format: "%02x", $0) }.joined() }
        #expect(hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(hex("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        #expect(hex("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq") == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        #expect(Digest.sha256(Data("abc".utf8)) == Digest.written(Data("abc".utf8)))
    }

    @Test func signingInAsksForThePlanUnderOurOwnName() async throws {
        let vault = Vault()
        // The answer needs the random word of this sign-in, so the server is made after it.
        let signIn = try await ChatGPTAccount(vault: vault).begin(port: 1455)
        let q = Dictionary(uniqueKeysWithValues: URLComponents(url: signIn.page, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value!) })
        #expect(signIn.page.absoluteString.hasPrefix("https://auth.openai.com/api/accounts/authorize?"))
        #expect(q["agent_name_hint"] == Brand.name && q["client_id"] == "dynamic_agent_client" && q["redirect_uri"] == "http://127.0.0.1:1455/auth/callback")
        #expect(q["scope"]!.contains(ChatGPTAccount.planScope) && q["code_challenge_method"] == "S256" && q["code_challenge"] == Digest.sha256(Data(signIn.verifier.utf8)).base64URL)
        #expect(!signIn.page.absoluteString.contains(signIn.verifier) && q["ext_agent_host_id"]!.hasPrefix("urn:uuid:"))

        let server = try MiniServer([Self.json(Self.tokens(1, id: Self.idToken(signIn)))]), account = Self.account(server, vault)
        try await account.finish(signIn, with: Self.answer(signIn))
        let sent = Self.form(server.requests[0])
        #expect(sent["code"] == "c" && sent["client_id"] == "oaiapp_1" && sent["code_verifier"] == signIn.verifier && sent["client_secret"] == nil)
        #expect(await account.isSignedIn)
        #expect(try await account.token() == "access-1" && server.requests.count == 2 && server.requests[1].line == "GET /keys HTTP/1.1")
        // The second time we are known, and this Mac keeps its random name.
        let again = try await account.begin(port: 1456)
        #expect(again.client == "oaiapp_1" && again.host == signIn.host && again.state != signIn.state && !again.page.absoluteString.contains("agent_name_hint"))
        #expect(throws: PlanProblem.answerNotOurs) { try again.read(Self.answer(again, "&code=c&client_id=oaiapp_2")) } // another account would answer
        #expect(try again.read(Self.answer(again, "&code=c")).client == "oaiapp_1")
        #expect(!vault.text.contains("@"), "nothing about the person is kept")
    }

    @Test func whatIsNotOursIsRefused() async throws {
        let signIn = PlanSignIn(client: nil, host: "h", port: 9)
        #expect(throws: PlanProblem.answerNotOurs) { try signIn.read(Self.answer(signIn, state: "guessed")) }
        #expect(throws: PlanProblem.answerNotOurs) { try signIn.read(URL(string: signIn.redirect + "?code=c")!) }
        #expect(throws: PlanProblem.answerNotOurs) { try signIn.read(URL(string: "\(signIn.redirect)?state=\(signIn.state)&state=x&code=c&client_id=a")!) }
        #expect(throws: PlanProblem.answerNotOurs) { try signIn.read(URL(string: "http://127.0.0.1:9/other?state=\(signIn.state)&code=c&client_id=a")!) }
        #expect(throws: PlanProblem.declined) { try signIn.read(Self.answer(signIn, "&error=access_denied")) }
        #expect(throws: PlanProblem.answerNotOurs) { try signIn.read(Self.answer(signIn, "&code=c")) } // no name of our own was given

        // An ID token for somebody else, for another sign-in, or too old. And one without the permission for the plan.
        for (id, scope, problem) in [(Self.idToken(signIn, audience: "other"), Self.permission, PlanProblem.answerNotOurs), (Self.idToken(signIn, nonce: "old"), Self.permission, .answerNotOurs),
                                     (Self.idToken(signIn, ends: 1_799_999_999), Self.permission, .answerNotOurs), ("x", Self.permission, .answerNotOurs), (Self.idToken(signIn), "openid email", .noPermission)] {
            let vault = Vault(), server = try MiniServer([Self.json(Self.tokens(1, scope: scope, id: id))]), account = Self.account(server, vault)
            await #expect(throws: problem) { try await account.finish(signIn, with: Self.answer(signIn)) }
            #expect(await !account.isSignedIn, "\(problem)")
        }
    }

    @Test func theModelsAreThoseOfTheAccount() async throws {
        let vault = Vault(), list: JSON = ["models": [["slug": "gpt-6.2-sol", "display_name": "GPT-6.2 Sol", "visibility": "list"], ["slug": "hidden", "visibility": "none"], ["slug": "gpt-9", "display_name": "GPT-9", "visibility": "list"]]]
        let server = try MiniServer([Self.json(list), Self.json(["error": ["code": "subscription_sharing_user_not_eligible"]], status: 403), Self.json(["detail": "not in your region"], status: 403)])
        try signedIn(vault, ends: 3_000)
        let account = Self.account(server, vault)
        #expect(try await account.models().map(\.id) == ["gpt-6.2-sol", "gpt-9"])
        #expect(server.requests[0].line == "GET /models HTTP/1.1" && server.requests[0].headers["authorization"] == "Bearer access-0")
        await #expect(throws: PlanProblem.notEligible) { try await account.models() }
        await #expect(throws: PlanProblem.refused("not in your region")) { try await account.models() }
    }

    @Test func aLargeCatalogKeepsAstraAndTheServersOrder() async throws {
        let vault = Vault()
        try signedIn(vault, ends: 3_000)
        let list: JSON = ["models": [
            ["slug": "gpt-6.3-astra", "display_name": "GPT-6.3 Astra", "visibility": "list",
             "base_instructions": .string(String(repeating: "x", count: 400_000))],
            ["slug": "hidden", "visibility": "hide"],
            ["slug": "gpt-6-luna", "visibility": "list"]
        ]]
        let server = try MiniServer([.stream(list.data, pieces: 16_384)])
        let choices = try await Self.account(server, vault).models()
        #expect(choices.map(\.id) == ["gpt-6.3-astra", "gpt-6-luna"])
        #expect(choices.first?.name == "GPT-6.3 Astra")
    }

    @Test func aBrokenCatalogIsNotAnEmptyListOrASignOut() async throws {
        let vault = Vault()
        try signedIn(vault, ends: 3_000)
        let server = try MiniServer([.stream(Data(#"{"models":["#.utf8)), Self.json(["models": []]), Self.json(["models": [["visibility": "hide", "slug": "internal"]]])])
        let account = Self.account(server, vault)
        await #expect(throws: PlanProblem.catalogUnavailable) { try await account.models() }
        for _ in 0..<2 { await #expect(throws: PlanProblem.noModels) { try await account.models() } }
        #expect(await account.isSignedIn)
    }

    @Test func astraIsAnExplicitChoiceAndNeverAnAutomaticUpgrade() throws {
        for id in ["openai", "chatgpt"] {
            let provider = try #require(Provider.named(id))
            #expect(provider.choices.contains { $0.id == "gpt-6.3-astra" && $0.name == "GPT-6.3 Astra" })
            #expect(provider.choices.first?.id == "gpt-6-luna")
            #expect(provider.helper(for: "gpt-6-luna")?.id == "gpt-6.2-sol")
        }
        let usage = TokenUsage(input: 100_000, output: 5_000)
        #expect(ModelCatalogue.dollars(usage, spec: "chatgpt:gpt-6.3-astra") == 0)
        #expect(ModelCatalogue.dollars(usage, spec: "openai:gpt-6.3-astra") == 1)
    }

    @Test func aSizeLimitNeverReturnsTruncatedJSON() async throws {
        let server = try MiniServer([.stream(Data(repeating: 32, count: 513), pieces: 256)])
        await #expect(throws: URLError.self) {
            try await HTTPStream.shared.fetch("http://127.0.0.1:\(server.port)/test", limit: 512)
        }
    }

    /// The signature is macOS's to check. What has to be right on every machine is that nothing passes without one.
    @Test func aTokenThatNobodySignedIsRefused() async throws {
        let signIn = PlanSignIn(client: nil, host: "h", port: 9), vault = Vault(), server = try MiniServer([Self.json(Self.tokens(1, id: Self.idToken(signIn)))]), at = "http://127.0.0.1:\(server.port)"
        let account = ChatGPTAccount(vault: vault, addresses: .init(authorize: at, token: at, revoke: at, issuer: "https://issuer", keys: at), http: HTTPStream(), now: { Self.noon })
        await #expect(throws: PlanProblem.answerNotOurs) { try await account.finish(signIn, with: Self.answer(signIn)) }
        #expect(TokenSignature.der(Data([200, 1]), Data([1, 0, 1])) == Data([0x30, 10, 2, 3, 0, 200, 1, 2, 3, 1, 0, 1]))
        #expect(TokenSignature.der(Data(repeating: 1, count: 256), Data([3])).prefix(8) == Data([0x30, 0x82, 1, 7, 2, 0x82, 1, 0]))
    }

    #if canImport(Security)
    /// Signed by openssl with a key that was thrown away.
    @Test func macOSKnowsAGoodSignature() {
        let key = "z61RpS0tEyQekhngmBTFzBHJjEBwrmO9xjmPXboRWbViSiOS4hU6IttoNU79ci73HMowisCCzwZ612FctaeccQ3A-ESv3v5lnzyZs5Kb8TND_PRNR9MblQK-uM0Tv6L8axxw1K9_C0FfWcGj-LsCcrJUUfMShVQbE44eiiwLswlWG6LQRFnmssLOfmtypoAQNVi6GTUYy7HMnAXa5ht0pi3BewLYYsTRyjZejEyFI6AjRNvvlI_YTcuRBDDvfiotFBexU09ZKwXqgG5GwQ-5ytTcbjktkjMmMQhzq5ufpLPEYQj1oEIIKX5Kbth3XVBPyMfCdix5wvyk7oCo0V2plw"
        let head = "eyJhbGciOiAiUlMyNTYiLCAia2lkIjogImsxIn0", body = "eyJzdWIiOiAidXNlci0xIn0", signature = "LhBhCYThcbmfoI_aEBjp3TKrZ9cPedI1_TcPoqLj6FVD3fQte_nK-AF3N7kwET_7rngT-B061v_sZuhQPrFVErgSLKvCnmAv0XviazKctxA2jolGXcG6n7cqEmXW-JU-o4gu8vQlS403_3E-5LxDvuP0Ra_Sceb5hFz2J1tYl3Sdq5fiD6WaSwI9HY1f9j5Rh_djj_dyadxPt0zpiWOJ_OnXJ3nFkxD6EcgMx2xsdPLmOCcVVKGGJsx51JM2edGTsWlw2F4d1nD56irbTcJS46GN79i2Z7bBQmPUz--b5HSp7xhiWrJlqh7q4DZUShVkFuK6OH-lKdu9pyXEAVxhdg"
        let keys: JSON = ["keys": [["kid": "k0", "kty": "RSA", "n": "AQAB", "e": "AQAB"], ["kid": "k1", "kty": "RSA", "n": .string(key), "e": "AQAB"]]]
        #expect(TokenSignature.isGood("\(head).\(body).\(signature)", keys))
        let other = Data(#"{"sub":"somebody else"}"#.utf8).base64URL, none = Data(#"{"alg":"none","kid":"k1"}"#.utf8).base64URL
        for bad in ["\(head).\(other).\(signature)", "\(head).\(body).", "\(none).\(body).\(signature)", "\(head).\(body).\(Data(repeating: 1, count: 256).base64URL)"] { #expect(!TokenSignature.isGood(bad, keys)) }
        #expect(!TokenSignature.isGood("\(head).\(body).\(signature)", ["keys": []]))
    }
    #endif

    private func signedIn(_ vault: Vault, ends: Double = 0) throws {
        vault.write(String(decoding: try JSONEncoder().encode(ChatGPTAccount.Tokens(client: "oaiapp_1", access: "access-0", refresh: "refresh-0", ends: Self.noon.addingTimeInterval(ends))), as: UTF8.self), for: "CHATGPT_PLAN")
    }

    @Test func manyAtOnceRenewOnce() async throws {
        let vault = Vault(), server = try MiniServer([.init(steps: [.pause(milliseconds: 80), .send(Self.tokens(1).data)])])
        try signedIn(vault, ends: 30)
        let account = Self.account(server, vault)
        let all = try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<12 { group.addTask { try await account.token() } }
            return try await group.reduce(into: Set<String>()) { $0.insert($1) }
        }
        #expect(all == ["access-1"] && server.requests.count == 1)
        #expect(Self.form(server.requests[0])["refresh_token"] == "refresh-0" && vault.text.contains("refresh-1") && !vault.text.contains("refresh-0"))
        // Good for an hour from then on.
        #expect(try await account.token() == "access-1" && server.requests.count == 1)
    }

    @Test func aRevokedOneAsksToSignInAgainAndABadLineDoesNot() async throws {
        let vault = Vault()
        try signedIn(vault)
        let busy = try MiniServer([.error(503)]), strict = try MiniServer([Self.json(["error": "invalid_grant"], status: 400)])
        let down = Self.account(busy, vault)
        await #expect(throws: PlanProblem.cannotReach) { try await down.token() }
        #expect(await down.isSignedIn, "a bad connection is no reason to forget the person")
        let revoked = Self.account(strict, vault)
        await #expect(throws: PlanProblem.signInAgain) { try await revoked.token() }
        #expect(await !revoked.isSignedIn)
        await #expect(throws: PlanProblem.signInAgain) { try await revoked.token() }
        #expect(busy.requests.count == 1 && strict.requests.count == 1)
    }

    @Test func signingOutForgetsAtOnceAndTellsOpenAI() async throws {
        let vault = Vault(), server = try MiniServer([Self.json([:])])
        try signedIn(vault, ends: 3_000)
        let account = Self.account(server, vault)
        await account.signOut()
        #expect(await !account.isSignedIn && server.requests.count == 1)
        #expect(Self.form(server.requests[0]) == ["token": "refresh-0", "token_type_hint": "refresh_token", "client_id": "oaiapp_1"])
        // Also when nobody can be reached.
        try signedIn(vault, ends: 3_000)
        await ChatGPTAccount(vault: vault, addresses: .init(authorize: "", token: "", revoke: "http://127.0.0.1:1/x", issuer: ""), http: HTTPStream()).signOut()
        #expect(!vault.text.contains("refresh-0"))
    }
}
