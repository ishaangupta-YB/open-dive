import Foundation
import OpenDiveCore

/// OpenAI's Responses API with its own computer tool, plus our element tools beside it. Nothing is
/// stored at OpenAI: every request carries the whole task, with reasoning in encrypted form.
///
/// On a ChatGPT plan OpenAI takes neither its own computer tool nor a limit for the length, and wants our tools in a group. Then the
/// model points with our tools, and the picture goes into a function's result. https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations
struct OpenAIFormat: WireFormat {
    let settings: ModelSettings
    private var isPlan: Bool { settings.provider.isPlan }
    private var points: CoordinateConvention? { isPlan ? settings.points : .imagePixels }
    private static let group = "mac"

    private var tools: [JSON] {
        func ours(_ all: [Tool]) -> [JSON] {
            // Strict mode would make every optional argument required.
            all.map { ["type": "function", "name": .string($0.name), "description": .string($0.about), "parameters": $0.schema, "strict": false] }
        }
        guard isPlan else { return [["type": "computer"]] + ours(Tool.elements + [.look]) }
        return [["type": "namespace", "name": .string(Self.group), "description": "See and use the apps on this computer.",
                 "tools": .array(ours(Tool.elements + [.look] + Tool.keyboard + (points == nil ? [] : Tool.points)))]]
    }

    func body(for exchanges: [Exchange]) -> JSON {
        var body: JSON = [
            "model": .string(settings.model), "stream": true, "store": false, "include": ["reasoning.encrypted_content"],
            "instructions": .string(Prompt.system(settings: settings, hasPoints: points != nil)),
            "tools": .array(tools),
            "input": .array(input(for: exchanges)),
        ]
        if !isPlan { body["max_output_tokens"] = .int(settings.maxTokens) }
        if let effort = settings.info?.effort { body["reasoning"] = ["effort": .string(effort)] }
        return body
    }

    private func input(for exchanges: [Exchange]) -> [JSON] {
        var input: [JSON] = []
        for round in Round.list(exchanges, settings: settings) {
            var outputs: [JSON] = [], words: [String] = []
            if let previous = round.previous {
                if let items = round.reply?.items, !items.isEmpty, let found = answers(to: items, in: previous) {
                    input += items
                    (outputs, words) = found
                } else {
                    input.append(["role": "assistant", "content": .string(previous.retold)])
                }
            }
            // The elements belong in a function's result and the picture in the computer tool's: only
            // tools may return many pictures, and a model that got one elsewhere asks for it again. If
            // the reply did not call one of them, we add that call.
            if !outputs.contains(where: { $0["type"] == "function_call_output" }) {
                let id: JSON = "look_\(round.generation)"
                var call: JSON = ["type": "function_call", "call_id": id, "name": "look", "arguments": "{}"]
                if isPlan { call["namespace"] = .string(Self.group) }
                input.append(call)
                outputs.append(["type": "function_call_output", "call_id": id, "output": ""])
            }
            if let shot = round.shot, !isPlan {
                if !outputs.contains(where: { $0["type"] == "computer_call_output" }) {
                    let id: JSON = "shot_\(round.generation)"
                    input.append(["type": "computer_call", "call_id": id, "status": "completed", "actions": [["type": "screenshot"]]])
                    outputs.append(Self.picture("", for: id))
                }
                outputs[outputs.lastIndex { $0["type"] == "computer_call_output" }!]["output"]?["image_url"] = .string(shot.dataURL)
            }
            let last = outputs.lastIndex { $0["type"] == "function_call_output" }!
            words = [outputs[last]["output"]?.string ?? ""] + words + [round.screen]
            let text = JSON.string(words.filter { !$0.isEmpty }.joined(separator: "\n\n"))
            let pictures = [isPlan ? round.shot?.dataURL : nil, round.signs?.dataURL].compactMap(\.self).map { ["type": "input_image", "image_url": .string($0), "detail": "original"] as JSON }
            outputs[last]["output"] = pictures.isEmpty ? text : .array([["type": "input_text", "text": text]] + pictures)
            input += outputs
            if !round.trusted.isEmpty { input.append(["role": "user", "content": .string(round.trusted.joined(separator: "\n\n"))]) }
        }
        return input
    }

    /// The results, and what to say about computer calls, whose results have no place for words.
    /// Nil when the reply cannot be sent back: OpenAI wants its safety checks acknowledged, and we do
    /// that only for steps the person approved. The turn is then retold in words.
    private func answers(to items: [JSON], in exchange: Exchange) -> (outputs: [JSON], words: [String])? {
        let decoder = ToolDecoder(screen: exchange.screen, convention: points)
        var answers = Answers(exchange), outputs: [JSON] = [], words: [String] = []
        for item in items where item["call_id"] != nil {
            let answer = answers.answer(Self.decisions(for: item, with: decoder)), id = item["call_id"] ?? ""
            guard item["type"] == "computer_call" else {
                outputs.append(["type": "function_call_output", "call_id": id, "output": .string(answer.text)])
                continue
            }
            var output = Self.picture(Self.noImage, for: id)
            if let checks = item["pending_safety_checks"]?.array, !checks.isEmpty {
                guard answer.wasApproved else { return nil }
                output["acknowledged_safety_checks"] = .array(checks)
            }
            outputs.append(output)
            words.append("Your computer call: \(answer.text)")
        }
        return (outputs, words)
    }

    private static func picture(_ url: String, for id: JSON) -> JSON {
        ["type": "computer_call_output", "call_id": id, "output": ["type": "computer_screenshot", "image_url": .string(url), "detail": "original"]]
    }

    /// The tool insists on a picture, also when the driver withheld it.
    private static let noImage = "data:image/png;base64," + PNG.encode(width: 32, height: 32, palette: [(200, 200, 200)]) { _, _ in 0 }.base64EncodedString()

    private static func decisions(for item: JSON, with decoder: ToolDecoder) -> [Decision] {
        if item["type"] == "computer_call" {
            var all: [Decision] = []
            for action in item["actions"]?.array ?? [] {
                all += decoder.decode { try $0.openAI(action) }
                if case .reject = all.last { break }
            }
            return all.isEmpty ? [.look] : all
        }
        let name = item["name"]?.string ?? ""
        return decoder.decode { d in
            guard let args = JSON(parsing: item["arguments"]?.string ?? ""), args.isObject else { throw ToolDecoder.Problem("the arguments are not valid JSON") }
            guard let found = try d.ours(name, args) else { throw ToolDecoder.Problem("there is no tool named \"\(ScreenText.clean(name, limit: 40))\"") }
            return found
        }
    }

    func reader(for exchanges: [Exchange]) -> any ReplyReader {
        Reader(state: ReplyState(settings: settings, exchanges: exchanges, points: points), exchanges: exchanges)
    }

    private struct Reader: ReplyReader {
        var state: ReplyState
        let exchanges: [Exchange]
        private(set) var isComplete = false

        init(state: ReplyState, exchanges: [Exchange]) { self.state = state; self.exchanges = exchanges }

        mutating func read(_ data: Data) throws -> [ModelEvent] {
            guard let event = JSON(parsing: data) else { return [] }
            switch event["type"]?.string {
            case "response.created": return state.usage.estimate(exchanges)
            case "response.output_text.delta":
                if let text = event["delta"]?.string, !text.isEmpty, !state.isClosed { return [.text(text)] }
            case "response.refusal.done": throw state.settings.declined(event["refusal"]?.string)
            case "response.output_item.done":
                guard let item = event["item"], !state.isClosed else { break }
                // A call that was cut off is marked, and must never run.
                guard item["status"] == nil || item["status"] == "completed" else { break }
                state.stored.items.append(item)
                guard item["call_id"] != nil else { break }
                let warnings = (item["pending_safety_checks"]?.array ?? []).map { $0["message"]?.string ?? $0["code"]?.string ?? "unspecified safety check" }
                return state.report(OpenAIFormat.decisions(for: item, with: state.decoder), warning: warnings.isEmpty ? nil : warnings.joined(separator: "; "))
            case "response.completed":
                isComplete = true
                return count(event) + (state.isClosed ? [] : [state.turn])
            case "response.incomplete":
                isComplete = true
                if event["response"]?["incomplete_details"]?["reason"] == "content_filter" { throw state.settings.declined(nil) }
                return count(event) + state.cutOff()
            case "response.failed", "error":
                let error = event["response"]?["error"] ?? event["error"] ?? event
                let status = ["rate_limit_exceeded": 429, "server_error": 500, "server_is_overloaded": 503][error["code"]?.string ?? ""] ?? 400
                throw state.settings.midReply((["error": error] as JSON).data, status: status)
            default: break
            }
            return []
        }

        private mutating func count(_ event: JSON) -> [ModelEvent] {
            guard let u = event["response"]?["usage"], u.isObject else { return [] }
            return state.usage.update(to: TokenUsage(input: u["input_tokens"]?.int ?? 0, cachedInput: u["input_tokens_details"]?["cached_tokens"]?.int ?? 0,
                                                     cacheWrite: u["input_tokens_details"]?["cache_write_tokens"]?.int ?? 0, output: u["output_tokens"]?.int ?? 0))
        }
    }
}

extension ToolDecoder {
    /// One entry of a `computer_call`.
    fileprivate func openAI(_ action: JSON) throws -> [Decision] {
        let held = action["keys"]?.array?.compactMap(\.string) ?? []
        func click(_ button: MouseButton, _ count: Int) throws -> [Decision] {
            guard let modifiers = KeyCombo.modifiers(held) else { throw Problem("unknown modifier") }
            return [.action(.click(try point(action["x"], action["y"]), button: button, count: count, modifiers: modifiers))]
        }
        switch action["type"]?.string {
        case "screenshot": return [.look]
        case "click":
            switch action["button"]?.string ?? "left" {
            case "left": return try click(.left, 1)
            case "right": return try click(.right, 1)
            case "wheel", "middle": return try click(.middle, 1)
            default: throw Problem("that mouse button does not exist here")
            }
        case "double_click": return try click(.left, 2)
        case "move": return [.action(.hover(try point(action["x"], action["y"])))]
        case "drag":
            guard let path = action["path"]?.array, path.count >= 2 else { throw Problem("a drag needs a start and an end") }
            // Written as {x, y} or as [x, y].
            let ends = try [path[0], path[path.count - 1]].map { try point($0["x"] ?? $0[0], $0["y"] ?? $0[1]) }
            return [.action(.drag(from: ends[0], to: ends[1]))]
        case "scroll":
            let dx = action["scroll_x"]?.number ?? 0, dy = action["scroll_y"]?.number ?? 0
            guard abs(dx) <= 20_000, abs(dy) <= 20_000 else { throw Problem("cannot scroll that far") }
            return [.action(.scroll(try point(action["x"], action["y"]), dx: dx, dy: dy))]
        case "type": return try typing(text(action, "text"), into: nil)
        case "keypress":
            guard let (key, modifiers) = KeyCombo.parse(parts: held) else { throw Problem("unknown key \"\(ScreenText.clean(held.joined(separator: "+"), limit: 40))\"") }
            return [.action(.key(key, modifiers: modifiers))]
        case "wait": return [try wait(seconds: action["ms"]?.number.map { $0 / 1000 } ?? 1)]
        case let other: throw Problem("\"\(ScreenText.clean(other ?? "", limit: 40))\" is not possible here")
        }
    }
}
