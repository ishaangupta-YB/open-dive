import Foundation
import OpenDiveCore

/// Anthropic's Messages API with its own computer toolset, plus our element tools beside it.
struct AnthropicFormat: WireFormat {
    let settings: ModelSettings

    /// We cannot do these, or not in a way that a stop could undo. A screenshot is redundant: every turn
    /// brings one.
    private static let withheld = ["screenshot", "zoom", "cursor_position", "hold_key", "left_mouse_down", "left_mouse_up"]

    func body(for exchanges: [Exchange]) -> JSON {
        let toolset: JSON = ["type": "computer_toolset_20260801", "configs": .object(Dictionary(uniqueKeysWithValues: Self.withheld.map { ($0, ["enabled": false]) }))]
        var body: JSON = [
            "model": .string(settings.model), "stream": true, "max_tokens": .int(settings.maxTokens),
            // One mark after the fixed part, and one that moves with the end of the conversation without
            // changing any message.
            "cache_control": ["type": "ephemeral"],
            "system": [["type": "text", "text": .string(Prompt.system(settings: settings, hasPoints: true)), "cache_control": ["type": "ephemeral"]]],
            "tools": .array([toolset] + Tool.elements.map { ["name": .string($0.name), "description": .string($0.about), "input_schema": $0.schema] }),
            "messages": .array(messages(for: exchanges)),
        ]
        if let effort = settings.info?.effort {
            body["thinking"] = ["type": effort == "none" ? "disabled" : "adaptive"]
            body["output_config"] = ["effort": .string(effort == "none" ? "low" : effort)]
        }
        return body
    }

    private func messages(for exchanges: [Exchange]) -> [JSON] {
        var messages: [JSON] = []
        // Claude's thinking is signed together with everything that was sent before it. Once old screens are left out, thinking from
        // before that is refused with a 400. It may be taken away from the front, and what comes after stays valid.
        let thoughtsFrom = max(settings.limits.cut(exchanges).since, settings.learnedAt)
        for (i, round) in Round.list(exchanges, settings: settings).enumerated() {
            var content: [JSON] = []
            var screen = [Self.text(round.screen)]
            if let shot = round.shot {
                screen.append(["type": "image", "source": ["type": "base64", "media_type": .string(shot.mimeType), "data": .string(shot.data.base64EncodedString())]])
            }
            if let signs = round.signs { screen.append(["type": "image", "source": ["type": "base64", "media_type": .string(signs.mimeType), "data": .string(signs.data.base64EncodedString())]]) }
            if let previous = round.previous {
                let kept = round.reply?.items.filter { i > thoughtsFrom || !Self.isThought($0) } ?? []
                messages.append(["role": "assistant", "content": .array(kept.isEmpty ? [Self.text(previous.retold)] : kept)])
                content = results(of: round.reply?.items ?? [], in: previous)
                // Anthropic checks what tools return for injected instructions, so the screen goes there.
                // A result marked as an error may only hold text.
                if let last = content.indices.last, content[last]["is_error"] == nil {
                    content[last]["content"] = .array((content[last]["content"]?.array ?? []) + screen)
                    screen = []
                }
            }
            content += round.trusted.map(Self.text) + screen
            messages.append(["role": "user", "content": .array(content)])
        }
        return messages
    }

    private static func isThought(_ block: JSON) -> Bool { block["type"] == "thinking" || block["type"] == "redacted_thinking" }
    private static func text(_ s: String) -> JSON { ["type": "text", "text": .string(s)] }

    private func results(of blocks: [JSON], in exchange: Exchange) -> [JSON] {
        let decoder = ToolDecoder(screen: exchange.screen, convention: .imagePixels)
        var answers = Answers(exchange)
        return blocks.filter { $0["type"] == "tool_use" }.map { call in
            let answer = answers.answer(Self.decisions(for: call, with: decoder))
            var result: JSON = ["type": "tool_result", "tool_use_id": call["id"] ?? "", "content": [Self.text(answer.text)]]
            result["toolset_name"] = call["toolset_name"]
            if answer.isError { result["is_error"] = true }
            return result
        }
    }

    private static func decisions(for call: JSON, with decoder: ToolDecoder) -> [Decision] {
        let name = call["name"]?.string ?? "", args = call["input"] ?? [:]
        return decoder.decode { d in
            let found = call["toolset_name"] == nil ? try d.ours(name, args) : try d.anthropic(name, args)
            guard let found else { throw ToolDecoder.Problem("there is no tool named \"\(ScreenText.clean(name, limit: 40))\"") }
            return found
        }
    }

    func reader(for exchanges: [Exchange]) -> any ReplyReader {
        Reader(state: ReplyState(settings: settings, exchanges: exchanges, points: .imagePixels))
    }

    private struct Reader: ReplyReader {
        var state: ReplyState
        private(set) var isComplete = false
        private var block: JSON?
        private var input = ""
        private var total = TokenUsage()

        init(state: ReplyState) { self.state = state }

        mutating func read(_ data: Data) throws -> [ModelEvent] {
            guard let event = JSON(parsing: data) else { return [] }
            switch event["type"]?.string {
            case "message_start": return count(event["message"]?["usage"])
            case "content_block_start":
                block = event["content_block"]
                input = ""
            case "content_block_delta":
                guard let delta = event["delta"] else { break }
                for field in ["text", "thinking", "signature"] {
                    guard let more = delta[field]?.string else { continue }
                    let sofar = block?[field]?.string ?? ""
                    block?[field] = .string(sofar + more)
                }
                input += delta["partial_json"]?.string ?? ""
                if let text = delta["text"]?.string, !text.isEmpty, !state.isClosed { return [.text(text)] }
            case "content_block_stop": return close()
            case "message_delta":
                let events = count(event["usage"])
                guard let reason = event["delta"]?["stop_reason"]?.string else { return events }
                isComplete = true
                switch reason {
                case "refusal": throw state.settings.declined(event["delta"]?["stop_details"]?["explanation"]?.string)
                case "max_tokens": return events + state.cutOff()
                case "model_context_window_exceeded": throw ModelError.tooLong(provider: state.settings.provider.name)
                default: return events + (state.isClosed ? [] : [state.turn])
                }
            case "error":
                let status = ["overloaded_error": 529, "rate_limit_error": 429, "invalid_request_error": 400][event["error"]?["type"]?.string ?? ""]
                throw state.settings.midReply(data, status: status)
            default: break
            }
            return []
        }

        private mutating func count(_ usage: JSON?) -> [ModelEvent] {
            guard let usage else { return [] }
            if let fresh = usage["input_tokens"]?.int {
                total.cachedInput = usage["cache_read_input_tokens"]?.int ?? 0
                total.cacheWrite = usage["cache_creation_input_tokens"]?.int ?? 0
                total.input = fresh + total.cachedInput + total.cacheWrite
            }
            total.output = usage["output_tokens"]?.int ?? total.output
            return state.usage.update(to: total)
        }

        private mutating func close() -> [ModelEvent] {
            guard var done = block, !state.isClosed else { return [] }
            block = nil
            guard done["type"] == "tool_use" else {
                // Empty text would be refused when it is sent back.
                if done["type"] != "text" || done["text"] != "" { state.stored.items.append(done) }
                return []
            }
            let parsed = input.isEmpty ? [:] : JSON(parsing: input)
            guard let parsed, parsed.isObject else {
                done["input"] = [:]
                state.stored.items.append(done)
                state.stored.problem = "the arguments of your last call were cut off or not valid JSON"
                return state.report([.reject("the arguments are not valid JSON")])
            }
            done["input"] = parsed
            state.stored.items.append(done)
            return state.report(AnthropicFormat.decisions(for: done, with: state.decoder))
        }
    }
}

extension ToolDecoder {
    /// Members of `computer_toolset_20260801`.
    fileprivate func anthropic(_ name: String, _ args: JSON) throws -> [Decision]? {
        func pair(_ field: String) throws -> Target { try point(args[field]?[0], args[field]?[1]) }
        func click(_ button: MouseButton, _ count: Int) throws -> [Decision] {
            [.action(.click(try pair("coordinate"), button: button, count: count, modifiers: try modifiers(args["text"]?.string)))]
        }
        switch name {
        case "screenshot": return [.look]
        case "left_click": return try click(.left, 1)
        case "right_click": return try click(.right, 1)
        case "middle_click": return try click(.middle, 1)
        case "double_click": return try click(.left, 2)
        case "triple_click": return try click(.left, 3)
        case "mouse_move": return [.action(.hover(try pair("coordinate")))]
        case "left_click_drag": return [.action(.drag(from: try pair("start_coordinate"), to: try pair("coordinate")))]
        case "scroll":
            let notches = args["scroll_amount"]?.number ?? 3
            guard notches > 0, notches <= 100 else { throw Problem("cannot scroll that far") }
            return [try scroll(pair("coordinate"), args["scroll_direction"]?.string, by: notches * Self.pointsPerNotch)]
        case "type": return try typing(text(args, "text"), into: nil)
        case "key": return try keys(text(args, "text"), times: args["repeat"]?.int ?? 1)
        case "wait": return [try wait(seconds: args["duration"]?.number ?? 1)]
        default: return nil
        }
    }

    /// About three lines of text, like one notch of a wheel.
    private static let pointsPerNotch = 100.0
}
