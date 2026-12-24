import Foundation
import OpenDiveCore
@testable import OpenDiveModels

/// Writes replies the way each provider's format does, for the cases that cannot be recorded on demand.
/// The shapes follow the recordings and each provider's documentation.
struct Dialect: Sendable, CustomStringConvertible {
    enum Part: Sendable {
        case text(String), thinking(String)
        /// One of our tools, with its arguments as raw text so that they can be broken.
        case tool(String, String)
        /// A click with the provider's own computer tool, carrying its safety flag.
        case flaggedClick(x: Int, y: Int, warning: String)
        /// Text and Return in one flagged call, which are two steps for us.
        case flaggedTyping(warning: String)
        /// A flagged call that only asks for the screen.
        case flaggedLook(warning: String)
        /// The start of a call whose arguments never end.
        case halfTool(String, String)
    }
    enum Ending: Sendable { case done, lengthLimit, refusal, overloaded, none }

    let format: Provider.Format
    var description: String { "\(format)" }
    static let all: [Dialect] = [Dialect(format: .chat), Dialect(format: .anthropic), Dialect(format: .openAI), Dialect(format: .gemini)]

    /// The tool result, or its nearest relative, that a request gives for each call.
    static let native: [Dialect] = all.filter { $0.format == .openAI || $0.format == .gemini }

    func client(port: UInt16, key: String = "canary-key-7Q2x", patience: ProviderClient.Patience = .init(attempts: 3, firstPause: 0.01, longestPause: 2, head: 5, idle: 5)) -> ProviderClient {
        let provider = Provider(id: "test", name: "Testing", format: format, url: "http://127.0.0.1:\(port)/v1", keys: ["TEST_KEY"])
        let info = ModelInfo(id: "test", name: "Test", speed: .fastest, trust: .standard, effort: "low", price: Price(1, cached: 0.1, 10))
        let settings = ModelSettings(provider: provider, model: "test-model", info: info, points: .imagePixels)
        return ProviderClient(profile: ModelProfile(id: "test"), format: format.make(settings), key: APIKey(value: key, provider: provider), patience: patience)
    }

    func reply(_ parts: [Part], _ ending: Ending = .done) -> Data {
        var events: [String] = opening
        for (i, part) in parts.enumerated() { events += write(part, i) }
        return Data((events + close(ending)).map { "data: \($0)\n\n" }.joined().utf8)
    }

    /// An error after the reply has begun, saying `message`.
    func lateError(_ message: String) -> Data {
        let error = switch format {
        case .chat: #"{"error":{"code":400,"message":\#(quote(message))}}"#
        case .anthropic: #"{"type":"error","error":{"type":"invalid_request_error","message":\#(quote(message))}}"#
        case .openAI: #"{"type":"response.failed","response":{"error":{"code":"invalid_prompt","message":\#(quote(message))}}}"#
        case .gemini: #"{"event_type":"error","error":{"code":"invalid_request","message":\#(quote(message))}}"#
        }
        return reply([], .none) + Data("data: \(error)\n\n".utf8)
    }

    private func quote(_ s: String) -> String { String(decoding: JSON.string(s).data, as: UTF8.self) }
    /// Cut into small pieces, as a real stream is.
    private func pieces(_ s: String) -> [String] { stride(from: 0, to: s.count, by: 5).map { quote(String(s.dropFirst($0).prefix(5))) } }

    private var opening: [String] {
        switch format {
        case .chat: [#"{"choices":[{"index":0,"delta":{"role":"assistant","content":""},"finish_reason":null}]}"#]
        case .anthropic: [#"{"type":"message_start","message":{"usage":{"input_tokens":10,"cache_read_input_tokens":90,"cache_creation_input_tokens":0,"output_tokens":1}}}"#]
        case .openAI: [#"{"type":"response.created","response":{"status":"in_progress"}}"#]
        case .gemini: [#"{"event_type":"interaction.created","interaction":{"status":"in_progress"}}"#]
        }
    }

    private func write(_ part: Part, _ i: Int) -> [String] {
        switch (format, part) {
        case (.chat, .text(let s)): return pieces(s).map { #"{"choices":[{"index":0,"delta":{"content":\#($0)}}]}"# }
        case (.chat, .thinking(let s)): return pieces(s).map { #"{"choices":[{"index":0,"delta":{"reasoning_content":\#($0)}}]}"# }
        case (.chat, .tool(let name, let args)), (.chat, .halfTool(let name, let args)):
            return [#"{"choices":[{"index":0,"delta":{"tool_calls":[{"index":\#(i),"id":"call_\#(i)","type":"function","function":{"name":"\#(name)","arguments":""}}]}}]}"#]
                + pieces(args).map { #"{"choices":[{"index":0,"delta":{"tool_calls":[{"index":\#(i),"function":{"arguments":\#($0)}}]}}]}"# }

        case (.anthropic, .text(let s)):
            return block(i, #"{"type":"text","text":""}"#, pieces(s).map { #"{"type":"text_delta","text":\#($0)}"# })
        case (.anthropic, .thinking(let s)):
            return block(i, #"{"type":"thinking","thinking":"","signature":""}"#, pieces(s).map { #"{"type":"thinking_delta","thinking":\#($0)}"# } + [#"{"type":"signature_delta","signature":"signed"}"#])
        case (.anthropic, .tool(let name, let args)), (.anthropic, .halfTool(let name, let args)):
            return block(i, #"{"type":"tool_use","id":"call_\#(i)","name":"\#(name)","input":{}}"#, pieces(args).map { #"{"type":"input_json_delta","partial_json":\#($0)}"# })

        case (.openAI, .text(let s)):
            return pieces(s).map { #"{"type":"response.output_text.delta","delta":\#($0)}"# }
                + [#"{"type":"response.output_item.done","item":{"type":"message","id":"msg_\#(i)","role":"assistant","status":"completed","content":[{"type":"output_text","text":\#(quote(s))}]}}"#]
        case (.openAI, .thinking):
            return [#"{"type":"response.output_item.done","item":{"type":"reasoning","id":"rs_\#(i)","summary":[],"encrypted_content":"signed"}}"#]
        case (.openAI, .tool(let name, let args)):
            return pieces(args).map { #"{"type":"response.function_call_arguments.delta","delta":\#($0)}"# }
                + [#"{"type":"response.output_item.done","item":{"type":"function_call","id":"fc_\#(i)","call_id":"call_\#(i)","name":"\#(name)","status":"completed","arguments":\#(quote(args))}}"#]
        case (.openAI, .halfTool(let name, let args)):
            return [#"{"type":"response.output_item.done","item":{"type":"function_call","id":"fc_\#(i)","call_id":"call_\#(i)","name":"\#(name)","status":"incomplete","arguments":\#(quote(args))}}"#]
        case (.openAI, .flaggedClick(let x, let y, let warning)):
            return [flaggedCall(i, #"{"type":"click","button":"left","x":\#(x),"y":\#(y)}"#, warning)]

        case (.gemini, .text(let s)): return step(i, #"{"type":"model_output"}"#, pieces(s).map { #"{"type":"text","text":\#($0)}"# })
        case (.gemini, .thinking): return step(i, #"{"type":"thought"}"#, [#"{"type":"thought_signature","signature":"signed"}"#])
        case (.gemini, .tool(let name, let args)), (.gemini, .halfTool(let name, let args)):
            return step(i, #"{"type":"function_call","id":"call_\#(i)","name":"\#(name)","arguments":{}}"#, pieces(args).map { #"{"type":"arguments_delta","arguments":\#($0)}"# })
        case (.gemini, .flaggedClick(let x, let y, let warning)):
            let args = #"{"x":\#(x),"y":\#(y),"intent":"go","safety_decision":{"decision":"require_confirmation","explanation":\#(quote(warning))}}"#
            return write(.tool("click", args), i)

        case (.openAI, .flaggedTyping(let warning)): return [flaggedCall(i, #"{"type":"type","text":"hi\n"}"#, warning)]
        case (.openAI, .flaggedLook(let warning)): return [flaggedCall(i, #"{"type":"screenshot"}"#, warning)]
        case (.gemini, .flaggedTyping(let warning)): return write(.tool("type", #"{"text":"hi","press_enter":true,"safety_decision":{"decision":"require_confirmation","explanation":\#(quote(warning))}}"#), i)
        case (.gemini, .flaggedLook(let warning)): return write(.tool("take_screenshot", #"{"safety_decision":{"decision":"require_confirmation","explanation":\#(quote(warning))}}"#), i)

        case (.chat, .flaggedClick), (.anthropic, .flaggedClick), (.chat, .flaggedTyping), (.anthropic, .flaggedTyping), (.chat, .flaggedLook), (.anthropic, .flaggedLook): fatalError("this format has no safety flags")
        }
    }

    private func flaggedCall(_ i: Int, _ action: String, _ warning: String) -> String {
        #"{"type":"response.output_item.done","item":{"type":"computer_call","id":"cu_\#(i)","call_id":"call_\#(i)","status":"completed","actions":[\#(action)],"pending_safety_checks":[{"id":"sc_1","code":"malicious_instructions","message":\#(quote(warning))}]}}"#
    }

    private func block(_ i: Int, _ start: String, _ deltas: [String]) -> [String] {
        [#"{"type":"content_block_start","index":\#(i),"content_block":\#(start)}"#] + deltas.map { #"{"type":"content_block_delta","index":\#(i),"delta":\#($0)}"# }
            + [#"{"type":"content_block_stop","index":\#(i)}"#]
    }

    private func step(_ i: Int, _ start: String, _ deltas: [String]) -> [String] {
        [#"{"event_type":"step.start","index":\#(i),"step":\#(start)}"#] + deltas.map { #"{"event_type":"step.delta","index":\#(i),"delta":\#($0)}"# }
            + [#"{"event_type":"step.stop","index":\#(i)}"#]
    }

    private func close(_ ending: Ending) -> [String] {
        switch (format, ending) {
        case (_, .none): []
        case (.chat, .overloaded): [#"{"error":{"code":502,"message":"upstream is overloaded"}}"#]
        case (.chat, _):
            [#"{"choices":[{"index":0,"delta":{},"finish_reason":"\#([.done: "tool_calls", .lengthLimit: "length", .refusal: "content_filter"][ending]!)"}]}"#,
             #"{"choices":[],"usage":{"prompt_tokens":100,"completion_tokens":20,"prompt_tokens_details":{"cached_tokens":90}}}"#, "[DONE]"]
        case (.anthropic, .overloaded): [#"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#]
        case (.anthropic, _):
            [#"{"type":"message_delta","delta":{"stop_reason":"\#([.done: "tool_use", .lengthLimit: "max_tokens", .refusal: "refusal"][ending]!)","stop_details":null},"usage":{"output_tokens":20}}"#,
             #"{"type":"message_stop"}"#]
        case (.openAI, .overloaded): [#"{"type":"response.failed","response":{"error":{"code":"server_error","message":"try again"}}}"#]
        case (.openAI, .refusal): [#"{"type":"response.refusal.done","refusal":"I cannot help with that"}"#]
        case (.openAI, _):
            [#"{"type":"response.\#(ending == .done ? "completed" : "incomplete")","response":{"incomplete_details":\#(ending == .done ? "null" : #"{"reason":"max_output_tokens"}"#),"usage":{"input_tokens":100,"input_tokens_details":{"cached_tokens":90},"output_tokens":20}}}"#]
        case (.gemini, .refusal): [#"{"event_type":"error","error":{"code":"safety","message":"Request blocked due to safety violations"}}"#]
        case (.gemini, .overloaded): [#"{"event_type":"error","error":{"code":"internal","message":"try again"}}"#]
        case (.gemini, _):
            [#"{"event_type":"interaction.completed","interaction":{"status":"\#([.done: "requires_action", .lengthLimit: "incomplete"][ending]!)","usage":{"total_input_tokens":100,"total_cached_tokens":90,"total_output_tokens":20}}}"#, "[DONE]"]
        }
    }
}
