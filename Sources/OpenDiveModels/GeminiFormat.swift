import Foundation
import OpenDiveCore

/// Google's Interactions API with its own computer tool, plus our element tools beside it. Nothing is
/// stored at Google: every request carries the whole task.
struct GeminiFormat: WireFormat {
    let settings: ModelSettings

    /// Google documents a grid of 0 to 999 that is divided by 1000.
    private static let points = CoordinateConvention.normalized(max: 1000)
    /// Holding something down across turns could outlive a stop.
    private static let withheld: [JSON] = ["mouse_down", "mouse_up", "key_down", "key_up"]

    func body(for exchanges: [Exchange]) -> JSON {
        var options: JSON = ["max_output_tokens": .int(settings.maxTokens)]
        if let effort = settings.info?.effort { options["thinking_level"] = .string(effort) }
        return [
            "model": .string(settings.model), "stream": true, "store": false, "generation_config": options,
            "system_instruction": .string(Prompt.system(settings: settings, hasPoints: true)),
            "tools": .array([["type": "computer_use", "environment": "desktop", "excluded_predefined_functions": .array(Self.withheld)]] + Tool.elements.map {
                ["type": "function", "name": .string($0.name), "description": .string($0.about), "parameters": $0.schema]
            }),
            "input": .array(input(for: exchanges)),
        ]
    }

    private func input(for exchanges: [Exchange]) -> [JSON] {
        var input: [JSON] = []
        for round in Round.list(exchanges, settings: settings) {
            var screen = [Self.text(round.screen)]
            if let shot = round.shot { screen.append(["type": "image", "data": .string(shot.data.base64EncodedString()), "mime_type": .string(shot.mimeType)]) }
            if let signs = round.signs { screen.append(["type": "image", "data": .string(signs.data.base64EncodedString()), "mime_type": .string(signs.mimeType)]) }
            if let previous = round.previous {
                if let items = round.reply?.items, !items.isEmpty, var results = results(of: items, in: previous) {
                    if let last = results.indices.last {
                        results[last]["result"] = .array((results[last]["result"]?.array ?? []) + screen)
                        screen = []
                    }
                    input += items + results
                } else {
                    input.append(["type": "model_output", "content": [Self.text(previous.retold)]])
                }
            }
            let content = round.trusted.map(Self.text) + screen
            if !content.isEmpty { input.append(["type": "user_input", "content": .array(content)]) }
        }
        return input
    }

    private static func text(_ s: String) -> JSON { ["type": "text", "text": .string(s)] }

    /// Nil when a step that needed the person's approval did not get it. The turn is then retold in words.
    private func results(of steps: [JSON], in exchange: Exchange) -> [JSON]? {
        let decoder = ToolDecoder(screen: exchange.screen, convention: Self.points)
        var answers = Answers(exchange), out: [JSON] = []
        for call in steps where call["type"] == "function_call" {
            let answer = answers.answer(Self.decisions(for: call, with: decoder))
            // Without `url` the API rejects results of its own tool, on desktops too. That is undocumented.
            var fields: JSON = ["outcome": .string(answer.text), "url": ""]
            if Self.warning(of: call) != nil {
                guard answer.wasApproved else { return nil }
                fields["safety_acknowledgement"] = true
            }
            out.append(["type": "function_result", "name": call["name"] ?? "", "call_id": call["id"] ?? "",
                        "result": [Self.text(String(decoding: fields.data, as: UTF8.self))]])
        }
        return out
    }

    private static func warning(of call: JSON) -> String? {
        guard let safety = call["arguments"]?["safety_decision"], safety["decision"] != "regular", safety["decision"] != "allowed" else { return nil }
        return safety["explanation"]?.string ?? "Google asks for confirmation"
    }

    private static func decisions(for call: JSON, with decoder: ToolDecoder) -> [Decision] {
        let name = call["name"]?.string ?? "", args = call["arguments"] ?? [:]
        return decoder.decode { d in
            if args["safety_decision"]?["decision"] == "blocked" { throw ToolDecoder.Problem("Google blocked this step") }
            guard let found = try d.ours(name, args) ?? d.gemini(name, args) else { throw ToolDecoder.Problem("there is no tool named \"\(ScreenText.clean(name, limit: 40))\"") }
            return found
        }
    }

    func reader(for exchanges: [Exchange]) -> any ReplyReader {
        Reader(state: ReplyState(settings: settings, exchanges: exchanges, points: Self.points), exchanges: exchanges)
    }

    private struct Reader: ReplyReader {
        var state: ReplyState
        let exchanges: [Exchange]
        private(set) var isComplete = false
        private var step: JSON?
        private var arguments = ""

        init(state: ReplyState, exchanges: [Exchange]) { self.state = state; self.exchanges = exchanges }

        mutating func read(_ data: Data) throws -> [ModelEvent] {
            guard let event = JSON(parsing: data) else { return [] } // "[DONE]"
            switch event["event_type"]?.string {
            case "interaction.created": return state.usage.estimate(exchanges)
            case "step.start":
                step = event["step"]
                arguments = ""
            case "step.delta": return read(delta: event["delta"] ?? [:])
            case "step.stop": return close()
            case "interaction.completed":
                isComplete = true
                let interaction = event["interaction"]
                let events = count(interaction?["usage"])
                switch interaction?["status"]?.string {
                case "incomplete", "budget_exceeded": return events + state.cutOff()
                case "failed", "cancelled": throw state.settings.midReply(data, status: nil)
                default: return events + (state.isClosed ? [] : [state.turn])
                }
            case "error":
                let status = ["invalid_request": 400, "failed_precondition": 400, "too_many_requests": 429, "rate_limit_exceeded": 429][event["error"]?["code"]?.string ?? ""]
                throw state.settings.midReply(data, status: status)
            default: break
            }
            return []
        }

        private mutating func read(delta: JSON) -> [ModelEvent] {
            switch delta["type"]?.string {
            case "arguments_delta": arguments += delta["arguments"]?.string ?? ""
            case "thought_signature": step?["signature"] = delta["signature"]
            case "text":
                guard let text = delta["text"]?.string, !text.isEmpty else { break }
                // Collected into one part, which is what a request takes.
                let sofar = step?["content"]?[0]?["text"]?.string ?? ""
                step?["content"] = [["type": "text", "text": .string(sofar + text)]]
                if !state.isClosed, step?["type"] == "model_output" { return [.text(text)] }
            default: break
            }
            return []
        }

        private mutating func close() -> [ModelEvent] {
            guard var done = step, !state.isClosed else { return [] }
            step = nil
            guard done["type"] == "function_call" else {
                state.stored.items.append(done)
                return []
            }
            if !arguments.isEmpty {
                guard let parsed = JSON(parsing: arguments), parsed.isObject else {
                    state.stored.items.append(done)
                    state.stored.problem = "the arguments of your last call were cut off or not valid JSON"
                    return state.report([.reject("the arguments are not valid JSON")])
                }
                done["arguments"] = parsed
            }
            state.stored.items.append(done)
            return state.report(GeminiFormat.decisions(for: done, with: state.decoder), warning: GeminiFormat.warning(of: done))
        }

        private mutating func count(_ u: JSON?) -> [ModelEvent] {
            guard let u, u.isObject else { return [] }
            return state.usage.update(to: TokenUsage(input: u["total_input_tokens"]?.int ?? 0, cachedInput: u["total_cached_tokens"]?.int ?? 0,
                                                     output: (u["total_output_tokens"]?.int ?? 0) + (u["total_thought_tokens"]?.int ?? 0)))
        }
    }
}

extension ToolDecoder {
    /// Desktop functions of the `computer_use` tool.
    fileprivate func gemini(_ name: String, _ args: JSON) throws -> [Decision]? {
        func click(_ button: MouseButton, _ count: Int) throws -> [Decision] { [.action(.click(try point(args["x"], args["y"]), button: button, count: count))] }
        switch name {
        case "take_screenshot": return [.look]
        case "click": return try click(.left, 1)
        case "double_click": return try click(.left, 2)
        case "triple_click": return try click(.left, 3)
        case "middle_click": return try click(.middle, 1)
        case "right_click": return try click(.right, 1)
        case "move": return [.action(.hover(try point(args["x"], args["y"])))]
        case "drag_and_drop": return [.action(.drag(from: try point(args["start_x"], args["start_y"]), to: try point(args["end_x"], args["end_y"])))]
        case "type": return try typing(text(args, "text") + (args["press_enter"] == true ? "\n" : ""), into: nil)
        case "press_key": return try keys(text(args, "key"))
        case "hotkey":
            let names = args["keys"]?.array?.compactMap(\.string) ?? []
            guard let (key, modifiers) = KeyCombo.parse(parts: names) else { throw Problem("unknown shortcut") }
            return [.action(.key(key, modifiers: modifiers))]
        case "scroll": return [try scroll(point(args["x"], args["y"]), ["direction": args["direction"] ?? "", "pixels": args["magnitude_in_pixels"] ?? 300])]
        default: return nil
        }
    }
}
