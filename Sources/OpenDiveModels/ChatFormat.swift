import Foundation
import OpenDiveCore

/// OpenAI's Chat Completions, which nearly every gateway and local server speaks. The model gets only
/// our own tools.
struct ChatFormat: WireFormat {
    let settings: ModelSettings

    private var tools: [Tool] { Tool.elements + Tool.keyboard + (settings.points == nil ? [] : Tool.points) }

    func body(for exchanges: [Exchange]) -> JSON {
        var body: JSON = [
            "model": .string(settings.model), "stream": true, "stream_options": ["include_usage": true], "max_tokens": .int(settings.maxTokens),
            "messages": .array(messages(for: exchanges)),
            "tools": .array(tools.map { ["type": "function", "function": ["name": .string($0.name), "description": .string($0.about), "parameters": $0.schema]] }),
        ]
        if let effort = settings.info?.effort {
            switch settings.provider.thinking {
            case .none: break
            case .reasoning: body["reasoning"] = ["effort": .string(effort)]
            case .reasoningEffort: body["reasoning_effort"] = .string(effort)
            case .deepSeek: if effort == "none" { body["thinking"] = ["type": "disabled"] }
            }
        }
        // Only Claude has to be asked to cache.
        if settings.isClaude {
            body["cache_control"] = ["type": "ephemeral"]
            if settings.provider.id == "vercel" { body["providerOptions"] = ["gateway": ["caching": "auto"]] }
        }
        return body
    }

    private func messages(for exchanges: [Exchange]) -> [JSON] {
        var messages: [JSON] = [["role": "system", "content": .string(Prompt.system(settings: settings, hasPoints: settings.points != nil))]]
        for round in Round.list(exchanges, settings: settings) {
            var screen = [round.screen]
            if let previous = round.previous {
                messages.append(round.reply?.items.first ?? ["role": "assistant", "content": .string(previous.retold)])
                let decoder = ToolDecoder(screen: previous.screen, convention: settings.points)
                var answers = Answers(previous)
                let calls = round.reply?.items.first?["tool_calls"]?.array ?? []
                for (i, call) in calls.enumerated() {
                    var text = answers.answer(Self.decisions(for: call, with: decoder)).text
                    if i == calls.count - 1 {
                        // Models trust what a tool returns less than what a user says, and the screen is not the user.
                        text += "\n\n" + screen.removeLast()
                    }
                    messages.append(["role": "tool", "tool_call_id": call["id"] ?? "", "content": .string(text)])
                }
            }
            var parts = (round.trusted + screen).map { ["type": "text", "text": .string($0)] as JSON }
            if let shot = round.shot { parts.append(["type": "image_url", "image_url": ["url": .string(shot.dataURL)]]) }
            if let signs = round.signs { parts.append(["type": "image_url", "image_url": ["url": .string(signs.dataURL)]]) }
            if !parts.isEmpty { messages.append(["role": "user", "content": .array(parts)]) }
        }
        return messages
    }

    fileprivate static func decisions(for call: JSON, with decoder: ToolDecoder) -> [Decision] {
        let name = call["function"]?["name"]?.string ?? ""
        let raw = call["function"]?["arguments"]?.string ?? ""
        return decoder.decode { d in
            guard let args = raw.isEmpty ? [:] : JSON(parsing: raw), args.isObject else { throw ToolDecoder.Problem("the arguments are not valid JSON") }
            guard let found = try d.ours(name, args) else { throw ToolDecoder.Problem("there is no tool named \"\(ScreenText.clean(name, limit: 40))\"") }
            return found
        }
    }

    func reader(for exchanges: [Exchange]) -> any ReplyReader { Reader(state: ReplyState(settings: settings, exchanges: exchanges, points: settings.points), exchanges: exchanges) }

    struct Reader: ReplyReader {
        private struct Call { var index: Int?, id: String, json: JSON, arguments = "", scan = ObjectScanner() }

        var state: ReplyState
        let exchanges: [Exchange]
        private(set) var isComplete = false
        /// Usage comes after the end of the reply, if at all.
        private(set) var isOver = false
        private var hasStarted = false
        private var message: JSON = ["role": "assistant", "content": ""]
        private var call: Call?
        private var lastID = ""

        init(state: ReplyState, exchanges: [Exchange]) { self.state = state; self.exchanges = exchanges }

        mutating func read(_ data: Data) throws -> [ModelEvent] {
            guard let chunk = JSON(parsing: data) else { // "[DONE]"
                isOver = isComplete
                return []
            }
            if let error = chunk["error"], error != .null {
                throw state.settings.midReply(data, status: error["code"]?.int)
            }
            var events: [ModelEvent] = []
            if !hasStarted {
                hasStarted = true
                if let name = chunk["model"]?.string, state.settings.isUnknown(answeredBy: name) { throw ModelError.modelNotFound(provider: state.settings.provider.name, model: state.settings.model) }
                events += state.usage.estimate(exchanges)
            }
            let choice = chunk["choices"]?[0]
            if let delta = choice?["delta"] {
                for field in ["reasoning_content", "reasoning"] { append(delta[field], to: field) }
                if let details = delta["reasoning_details"]?.array { message["reasoning_details"] = .array((message["reasoning_details"]?.array ?? []) + details) }
                if let refusal = delta["refusal"]?.string, !refusal.isEmpty { throw state.settings.declined(refusal) }
                if let text = delta["content"]?.string, !text.isEmpty {
                    append(delta["content"], to: "content")
                    events.append(.text(text))
                }
                for piece in delta["tool_calls"]?.array ?? [] { events += read(call: piece) }
            }
            if let reason = choice?["finish_reason"]?.string, !isComplete {
                isComplete = true
                switch reason {
                case "content_filter": throw state.settings.declined(nil)
                case "length": events += state.cutOff()
                default:
                    events += closeCall()
                    sync()
                    events.append(state.turn)
                }
            }
            if let u = chunk["usage"], u.isObject {
                let details = u["prompt_tokens_details"]
                events += state.usage.update(
                    to: TokenUsage(input: u["prompt_tokens"]?.int ?? 0, cachedInput: details?["cached_tokens"]?.int ?? 0,
                                   cacheWrite: details?["cache_write_tokens"]?.int ?? 0, output: u["completion_tokens"]?.int ?? 0),
                    reported: u["cost"]?.number)
                isOver = isComplete
            }
            return events
        }

        private mutating func append(_ piece: JSON?, to field: String) {
            guard let text = piece?.string, !text.isEmpty else { return }
            message[field] = .string((message[field]?.string ?? "") + text)
        }

        private mutating func read(call piece: JSON) -> [ModelEvent] {
            var events: [ModelEvent] = []
            let index = piece["index"]?.int, id = piece["id"]?.string ?? "", name = piece["function"]?["name"]?.string ?? ""
            // Some servers give every call the same index, and some repeat ids or send empty ones.
            let isNew = call.map { index != $0.index || (!id.isEmpty && id != $0.id) } ?? (!name.isEmpty && (id.isEmpty || id != lastID))
            if isNew {
                events += closeCall()
                var json = piece
                json["index"] = nil
                call = Call(index: index, id: id, json: json)
            }
            guard call != nil else { return events }
            let text = piece["function"]?["arguments"]?.string ?? ""
            call?.arguments += text
            call?.scan.read(text)
            return call?.scan.isComplete == true ? events + closeCall() : events
        }

        private mutating func closeCall() -> [ModelEvent] {
            guard let call, !state.isClosed else { return [] }
            self.call = nil
            lastID = call.id
            var json = call.json
            let isValid = call.arguments.isEmpty || JSON(parsing: call.arguments)?.isObject == true
            json["function"] = ["name": json["function"]?["name"] ?? "", "arguments": .string(call.arguments)]
            let decisions = ChatFormat.decisions(for: json, with: state.decoder)
            if !isValid || call.arguments.isEmpty {
                // Sent back as it was, a provider would refuse the whole conversation.
                json["function"]?["arguments"] = "{}"
                if !isValid { state.stored.problem = "the arguments of your last call were not valid JSON" }
            }
            message["tool_calls"] = .array((message["tool_calls"]?.array ?? []) + [json])
            sync()
            return state.report(decisions)
        }

        private mutating func sync() { state.stored.items = [message] }
    }
}

/// Notices the moment a streamed JSON object is complete, without waiting for the provider to say so.
struct ObjectScanner {
    private var depth = 0, inString = false, isEscaped = false, isEmpty = true

    /// False for `{}`, which some servers send first as a placeholder.
    private(set) var isComplete = false

    mutating func read(_ text: String) {
        for byte in text.utf8 {
            if inString {
                if isEscaped { isEscaped = false } else if byte == UInt8(ascii: "\\") { isEscaped = true } else if byte == UInt8(ascii: "\"") { inString = false }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""): inString = true; isEmpty = false
            case UInt8(ascii: "{"), UInt8(ascii: "["): depth += 1
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                depth -= 1
                isComplete = depth == 0 && !isEmpty
            default: break
            }
        }
    }
}
