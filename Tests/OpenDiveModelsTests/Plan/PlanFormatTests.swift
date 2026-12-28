import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import OpenDiveCore
import OpenDiveTestKit
import Testing
@testable import OpenDiveModels

/// What goes to OpenAI on a ChatGPT plan, and what must never happen when the plan says no.
@Suite(.timeLimit(.minutes(1))) struct PlanFormatTests {
    private let shot = Screenshot(data: Data([1, 2, 3]), mimeType: "image/jpeg", viewport: Viewport(screen: Rect(x: 0, y: 0, width: 800, height: 600), image: Size(width: 800, height: 600))!)

    private func provider(_ port: UInt16) -> Provider { Provider(id: "chatgpt", name: "ChatGPT plan", format: .openAI, url: "http://127.0.0.1:\(port)/v1/responses", isPlan: true) }
    private func settings(_ port: UInt16 = 1) -> ModelSettings { ModelSettings(provider: provider(port), model: "gpt-6-luna", info: ModelCatalogue.info(for: "gpt-6-luna"), points: .imagePixels) }

    private func signedIn(_ port: UInt16, ends: Double = 3_000) throws -> ChatGPTAccount {
        let vault = AccountTests.Vault()
        vault.write(String(decoding: try JSONEncoder().encode(ChatGPTAccount.Tokens(client: "oaiapp_1", access: "access-0", refresh: "refresh-0", ends: Date().addingTimeInterval(ends))), as: UTF8.self), for: "CHATGPT_PLAN")
        let at = "http://127.0.0.1:\(port)"
        return ChatGPTAccount(vault: vault, addresses: .init(authorize: at, token: at + "/token", revoke: at, issuer: at), http: HTTPStream())
    }
    private func client(_ port: UInt16, _ account: ChatGPTAccount) -> ProviderClient {
        ProviderClient(profile: ModelProfile(id: "chatgpt:gpt-6-luna"), format: OpenAIFormat(settings: settings(port)), key: nil, plan: account, patience: .init(attempts: 3, firstPause: 0.01, longestPause: 2, head: 5, idle: 5), http: HTTPStream())
    }

    /// The list is OpenAI's own, read on 2026-12-27.
    @Test func nothingThatThePlanRefusesIsSent() throws {
        let format = OpenAIFormat(settings: settings()), first: [HistoryItem] = [.user("write milk"), .observation(notes(1, screenshot: shot))]
        let click = Action.click(.element(notes(1).elements[0].id))
        let later = first + [.assistantText("I open a note."), .result(click, .verified), .observation(notes(2, screenshot: shot))]
        for history in [first, later] {
            let body = format.body(for: Exchange.list(from: history)), text = String(decoding: body.data, as: UTF8.self)
            guard case .object(let fields) = body else { Issue.record("no object"); return }
            let refused = ["background", "conversation", "max_output_tokens", "max_tool_calls", "metadata", "moderation", "multi_agent", "prompt", "prompt_cache_retention", "safety_identifier", "temperature", "top_logprobs", "top_p",
                           "truncation", "user", "previous_response_id"]
            #expect(Set(fields.keys).isDisjoint(with: refused))
            #expect(body["store"] == false && body["stream"] == true && body["input"]?.array != nil)
            #expect(!text.contains("\"computer\"") && !text.contains("computer_call") && !text.contains("\"role\":\"system\""))
            // One group with all of our tools, the pointing ones too.
            let tools = try #require(body["tools"]?.array)
            #expect(tools.count == 1 && tools[0]["type"] == "namespace")
            let names = Set(tools[0]["tools"]?.array?.compactMap { $0["name"]?.string } ?? [])
            #expect(names.isSuperset(of: ["click_element", "click_at", "drag", "look"]), "\(names)")
            // The newest picture is in the last result, next to its words.
            let result = try #require(body["input"]?.array?.last { $0["type"] == "function_call_output" }), parts = try #require(result["output"]?.array)
            #expect(parts.map { $0["type"]?.string } == ["input_text", "input_image"] && parts[1]["image_url"]?.string == shot.dataURL)
            for call in body["input"]?.array ?? [] where call["type"] == "function_call" { #expect(call["namespace"] == "mac") }
        }
    }

    /// With a key everything is as before.
    @Test func aKeyKeepsOpenAIsOwnTool() {
        var own = settings()
        own.provider.isPlan = false
        let body = OpenAIFormat(settings: own).body(for: Exchange.list(from: [.user("x"), .observation(notes(1, screenshot: shot))]))
        #expect(body["max_output_tokens"] != nil && body["tools"]?[0]?["type"] == "computer")
    }

    @Test func aTurnRunsOnThePlan() async throws {
        let dialect = Dialect(format: .openAI), server = try MiniServer([.stream(dialect.reply([.tool("click_at", #"{"x":70,"y":50}"#)]))])
        let events = try await collect(client(server.port, try signedIn(server.port)).next([.user("press it"), .observation(notes(1, screenshot: shot))]))
        #expect(events.actions == [.click(.point(Point(x: 70, y: 50)))])
        #expect(server.requests.count == 1 && server.requests[0].headers["authorization"] == "Bearer access-0")
        #expect(events.usage.dollars == 0, "the plan is paid already")
    }

    @Test func aTokenThatIsTooOldIsRenewedFirst() async throws {
        let dialect = Dialect(format: .openAI), server = try MiniServer([AccountTests.json(AccountTests.tokens(1)), .stream(dialect.reply([.text("hello")]))])
        _ = try await collect(client(server.port, try signedIn(server.port, ends: 5)).next([.user("x"), .observation(notes(1))]))
        #expect(server.requests.map(\.line) == ["POST /token HTTP/1.1", "POST /v1/responses HTTP/1.1"] && server.requests[1].headers["authorization"] == "Bearer access-1")
    }

    /// ADR-0004: the task ends and says so. It is not asked again, and nobody who costs money steps in.
    @Test(arguments: [("subscription_sharing_usage_limit_exceeded", 429, PlanProblem.limitReached(after: nil)), ("subscription_sharing_user_not_eligible", 403, .notEligible),
                      ("subscription_sharing_invalid_user", 401, .signInAgain), ("chatpass_v2_scope_not_authorized", 403, .noPermission)])
    func aNoFromThePlanIsANo(code: String, status: Int, problem: PlanProblem) async throws {
        let body = #"{"error":{"code":"\#(code)","message":"no"}}"#
        // Before the reply begins, and in the middle of it.
        let late = MiniServer.Reply.stream(Data("data: {\"type\":\"response.created\"}\n\ndata: {\"type\":\"response.failed\",\"response\":\(body)}\n\n".utf8))
        for reply in [MiniServer.Reply.error(status, body), late] {
            let server = try MiniServer([reply]), account = try signedIn(server.port)
            await #expect(throws: ModelError.plan(problem)) { try await collect(client(server.port, account).next([.user("x"), .observation(notes(1))])) }
            #expect(server.requests.count == 1 && !ModelError.plan(problem).mayWorkElsewhere)
            #expect(await account.isSignedIn, "only OpenAI's sign-in itself may end it")
        }
    }

    @Test func theTokenGoesToOpenAIAndToNobodyElse() async throws {
        let account = ChatGPTAccount(vault: AccountTests.Vault())
        for address in ["https://api.openai.com.evil.example/v1/responses", "http://api.openai.com/v1/responses", "https://chatgpt.com/backend-api", "http://127.0.0.1:9/v1"] {
            var request = URLRequest(url: URL(string: address)!)
            await #expect(throws: ModelError.insecureAddress(URL(string: address)!.host!)) { try await account.attach(to: &request) }
            #expect(request.value(forHTTPHeaderField: "authorization") == nil)
        }
        #expect(URL(string: Provider.chatGPT.url)?.host == "api.openai.com" && !Provider.chatGPT.isVerifiedByUs, "nobody has used it with an account yet, and Settings has to say so")
        #expect(Provider.chatGPT.receiver(model: "x").name.hasPrefix("OpenAI") && Provider.chatGPT.facts(model: "x").place.contains("OpenAI"))
    }
}
