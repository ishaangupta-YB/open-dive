import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveModels

/// Nobody has tried Vultr with a key yet. The bodies are what https://api.vultrinference.com/docs shows and describes; the 401 was
/// answered to a wrong key on 2026-12-26.
@Suite struct VultrTests {
    private let vultr = Provider.named("vultr")!

    private func format(_ model: String = "deepseek-v4.1-flash-1214:free") -> any WireFormat {
        let info = ModelCatalogue.info(for: model)
        return vultr.format.make(ModelSettings(provider: vultr, model: model, info: info, points: info?.points))
    }

    /// `concepts/streaming`: thinking as `reasoning`, a call in pieces, then the usage with an empty choice that repeats the end.
    private func reply(from model: String = "deepseek-v4.1-flash-1214") -> [String] {
        func chunk(_ rest: String) -> String { #"{"id":"chatcmpl-1","object":"chat.completion.chunk","created":1790000000,"model":"\#(model)",\#(rest)}"# }
        return [
            chunk(#""choices":[{"index":0,"delta":{"role":"assistant","content":""},"logprobs":null,"finish_reason":null,"native_finish_reason":null}]"#),
            chunk(#""choices":[{"index":0,"delta":{"reasoning":"The title first."},"finish_reason":null}]"#),
            chunk(#""choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"id":"call_1","type":"function","function":{"name":"set_value","arguments":""}}]},"finish_reason":null}]"#),
            chunk(#""choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\"id\":\"e2\","}}]},"finish_reason":null}]"#),
            chunk(#""choices":[{"index":0,"delta":{"tool_calls":[{"index":0,"function":{"arguments":"\"text\":\"Shopping\"}"}}]},"finish_reason":"tool_calls"}]"#),
            chunk(#""choices":[{"index":0,"delta":{},"finish_reason":"tool_calls","native_finish_reason":"tool_calls"}],"usage":{"prompt_tokens":3000,"completion_tokens":40,"total_tokens":3040,"prompt_tokens_details":{"cached_tokens":1000},"completion_tokens_details":{"reasoning_tokens":4}}"#),
            "[DONE]",
        ]
    }

    private func read(_ chunks: [String], with format: any WireFormat) throws -> [ModelEvent] {
        var reader = format.reader(for: [Exchange(screen: notes(1))]), all: [ModelEvent] = []
        for chunk in chunks { all += try reader.read(Data(chunk.utf8)) }
        #expect(reader.isComplete && reader.isOver)
        return all
    }

    @Test func aDocumentedReplyIsUnderstoodAndPricedAsVultrDoes() throws {
        let events = try read(reply(), with: format("deepseek-v4.1-flash-1214"))
        #expect(events.actions == [.setValue(ElementID(generation: 1, index: 2), "Shopping")] && events.rejections.isEmpty)
        #expect(events.usage.input == 3000 && events.usage.cachedInput == 1000 && events.usage.output == 40)
        #expect(abs(events.usage.dollars! - (2000 * 0.15 + 1000 * 0.06 + 40 * 0.60) / 1e6) < 1e-9)
        #expect(try read(reply(), with: format()).usage.dollars == 0)
    }

    /// A mistyped name is answered by Vultr's default model, and a test that passes would hide that.
    @Test func aNameThatVultrDoesNotKnowIsSaid() throws {
        #expect(throws: ModelError.modelNotFound(provider: "Vultr", model: "qwen4-35b")) { try read(reply(), with: format("qwen4-35b")) }
        #expect(try read(reply(from: "qwen4-35b-a3b"), with: format("qwen4-35b-a3b")).actions.count == 1)
    }

    @Test func theRequestGoesToTheDocumentedPlaceWithoutThinking() throws {
        let environment = ["VULTR_API_KEY": "opens-the-whole-account", "VULTR_INFERENCE_API_KEY": "canary"]
        let client = try #require(try ModelFactory.client("vultr:deepseek-v4.1-flash-1214:free", environment: environment) as? ProviderClient)
        let request = try client.request(for: Exchange.list(from: [.user("Go."), .observation(notes(1, screenshot: Calibration.picture))]))
        #expect(request.url?.absoluteString == "https://api.vultrinference.com/v1/chat/completions" && request.value(forHTTPHeaderField: "authorization") == "Bearer canary")
        let body = try #require(JSON(parsing: request.httpBody!))
        #expect(body["model"]?.string == "deepseek-v4.1-flash-1214:free" && body["reasoning"]?["effort"]?.string == "none")
        #expect(String(decoding: request.httpBody!, as: UTF8.self).contains("image_url"))
        #expect(throws: ModelError.missingKey(provider: "Vultr", variable: "VULTR_INFERENCE_API_KEY")) { try ModelFactory.client("vultr:x", environment: ["VULTR_API_KEY": "k"]) }
    }

    @Test(arguments: [
        (401, #"{"error":{"code":401,"message":"Invalid API key","type":"auth_error","metadata":{"error_type":"authentication"}}}"#, ModelError.badKey(provider: "Vultr")),
        (402, #"{"error":{"code":402,"message":"This model requires a funded account.","type":"payment_required"}}"#, .noCredit(provider: "Vultr")),
        (429, #"{"error":{"code":429,"message":"Rate limit exceeded. Please retry later.","type":"rate_limit_error","metadata":{"error_type":"rate_limit_exceeded"}}}"#, .rateLimited(provider: "Vultr", retryAfter: 30)),
        (503, #"{"error":{"code":503,"message":"The model is restarting.","type":"server_error","metadata":{"error_type":"provider_overloaded"}}}"#, .overloaded(provider: "Vultr", status: 503, retryAfter: 30)),
        (400, #"{"error":{"code":400,"message":"Your input is ~1203887 tokens, which exceeds the model context limit of 1048576. Please shorten your messages.","type":"validation_error","metadata":{"error_type":"context_length_exceeded"}}}"#, .tooLong(provider: "Vultr")),
    ]) func documentedErrorsAreNamed(_ status: Int, _ body: String, _ expected: ModelError) {
        #expect(ModelError.from(status: status, body: Data(body.utf8), retryAfter: 30, provider: "Vultr", model: "deepseek-v4.1-flash-1214") == expected)
    }

    @Test func anErrorInsideAReplyIsNotTheEndOfIt() throws {
        let late = #"{"id":"chatcmpl-1","model":"deepseek-v4.1-flash-1214","error":{"code":504,"message":"The AI service is taking too long to respond.","type":"timeout_error","metadata":{"error_type":"timeout"}},"choices":[{"index":0,"delta":{"content":""},"finish_reason":"error"}]}"#
        #expect(throws: ModelError.overloaded(provider: "Vultr", status: 504)) { try read([reply()[0], late], with: format()) }
    }
}
