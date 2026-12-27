import Foundation
import OpenDiveCore

/// A tool of ours, in no provider's format. Every model gets the element tools. Models without a
/// computer tool of their own also get the pointer and keyboard ones.
struct Tool: Sendable, Hashable {
    struct Parameter: Sendable, Hashable {
        var name: String, type: String, about: String, isRequired: Bool, choices: [String] = []
    }
    var name: String, about: String, parameters: [Parameter]

    var schema: JSON {
        var properties: [String: JSON] = [:]
        for p in parameters {
            var field: JSON = ["type": .string(p.type), "description": .string(p.about)]
            if !p.choices.isEmpty { field["enum"] = .array(p.choices.map { .string($0) }) }
            properties[p.name] = field
        }
        return ["type": "object", "properties": .object(properties), "additionalProperties": false,
                "required": .array(parameters.filter(\.isRequired).map { .string($0.name) })]
    }
}

extension Tool {
    private static func need(_ name: String, _ type: String, _ about: String, _ choices: [String] = []) -> Parameter {
        Parameter(name: name, type: type, about: about, isRequired: true, choices: choices)
    }
    private static func may(_ name: String, _ type: String, _ about: String, _ choices: [String] = []) -> Parameter {
        Parameter(name: name, type: type, about: about, isRequired: false, choices: choices)
    }
    private static let element = need("id", "string", "Element id from the newest screen, such as e12")
    private static let clicking = [may("button", "string", "Default left", ["left", "right", "middle"]),
                                   may("count", "integer", "2 for a double click. Default 1"),
                                   may("modifiers", "string", "Keys to hold, such as cmd or cmd+shift")]
    private static let scrolling = [need("direction", "string", "Where to look", ["up", "down", "left", "right"]),
                                    may("pixels", "integer", "Default 400. More than the list is high skips what lies between")]
    private static let point = [need("x", "number", "In the newest screenshot"), need("y", "number", "In the newest screenshot")]

    static let elements: [Tool] = [
        Tool(name: "click_element", about: "Click a listed element. Works even if it is covered or in the background.", parameters: [element] + clicking),
        Tool(name: "type_into", about: "Type text at the end of what an element holds. Without id, types wherever the cursor is.",
             parameters: [need("text", "string", "Exactly what to type"), may("id", "string", element.about)]),
        Tool(name: "set_value", about: "Replace everything in a text field, choose an entry of a popup by its exact name, or move a slider. Not for menus or checkboxes: click those.",
             parameters: [element, need("text", "string", "The new value, or the name of the entry")]),
        Tool(name: "scroll_element", about: "Scroll a listed element.", parameters: [element] + scrolling),
        Tool(name: "drag_element", about: "Drag one listed element onto another, such as a file onto a folder. Of files and folders, this one and those in `with` travel; they need not be selected before. Without `with`, files that are selected together travel together. This is how files are moved: one call for each folder, not copy and paste. From one cell of a sheet to another it selects everything between. To select rows or text, click the first, then the last with modifiers shift.",
             parameters: [element, need("to", "string", "Id of the element to drop it on. Two may have the same name: a file goes to one marked folder, not to the sidebar"),
                          may("with", "string", "Ids of more files or folders that go to the same place, separated by spaces, such as e14 e15")]),
        Tool(name: "open_app", about: "Open an installed application or bring it to the front. Not for a section, tab or page inside one.", parameters: [need("name", "string", "Its name, such as Notes")]),
        Tool(name: "open_url", about: "Open a web page in the default browser.", parameters: [need("url", "string", "Full address")]),
        Tool(name: "finish", about: "End the task: when it is done and you can see that, or when you need the user.",
             parameters: [need("summary", "string", "One or two sentences to the user: what was done, or what you need")]),
        draw,
    ]

    /// For showing instead of doing. Changes nothing on the desktop.
    static let draw = Tool(name: "draw", about: "Draw on the user's screen to explain or point something out. Only when they ask to be shown or told something about what is on it. It never clicks anything.",
                           parameters: [need("shape", "string", "step is a number for instructions in order, bubble is text beside something, badge a standing label, clear removes everything", Mark.Shape.allCases.map(\.rawValue) + ["clear"]),
                                        may("id", "string", "The element it belongs to"), may("text", "string", "Short words to show with it"), may("number", "integer", "For step"),
                                        may("points", "string", "For line only: x,y pairs in the newest screenshot, separated by spaces"),
                                        may("color", "string", "For everything drawn. Only if the user wants another one", Mark.Color.allCases.map(\.rawValue))])

    /// Not offered where we can avoid it. Every turn brings a new screen anyway, and Claude Haiku spent a
    /// turn on this after every step without a visible effect (5 of 5 runs with it, 0 of 5 without).
    static let look = Tool(name: "look", about: "See the screen again. You always get the newest one, so use this only while something is still loading.", parameters: [])

    static let keyboard: [Tool] = [
        Tool(name: "press_key", about: "Press a key or shortcut.", parameters: [need("keys", "string", "Such as enter, escape, down or cmd+shift+s")]),
        Tool(name: "wait", about: "Wait for something slow, then look again.", parameters: [need("seconds", "number", "At most 30")]),
    ]

    static let points: [Tool] = [
        Tool(name: "click_at", about: "Click a point in the screenshot. Only for things that are not listed as elements.", parameters: point + clicking),
        Tool(name: "hover_at", about: "Rest the pointer on a point.", parameters: point),
        Tool(name: "scroll_at", about: "Scroll at a point.", parameters: point + scrolling),
        Tool(name: "drag", about: "Press at one point, move to another and release.",
             parameters: [need("from_x", "number", "Start"), need("from_y", "number", "Start"), need("to_x", "number", "End"), need("to_y", "number", "End")]),
    ]
}

/// What one tool call means.
enum Decision: Hashable, Sendable {
    case action(Action), look, show(Drawing), finish(String), reject(String)
}

/// Turns tool calls into decisions about one screen. Has no memory, so the same call always decodes
/// the same way when the turn is replayed.
struct ToolDecoder {
    let screen: Snapshot?
    /// Nil when it is not known how this model counts, which makes every point unusable.
    let convention: CoordinateConvention?

    init(screen: Snapshot?, convention: CoordinateConvention?) { self.screen = screen; self.convention = convention }

    struct Problem: Error { let why: String; init(_ why: String) { self.why = why } }

    /// Decodes with `body`, turning anything it throws into a rejection.
    func decode(_ body: (ToolDecoder) throws -> [Decision]) -> [Decision] {
        do { return try body(self).map(byName) } catch { return [.reject((error as? Problem)?.why ?? "\(error)")] }
    }

    /// A row is twenty points high. A model that dragged files by coordinates was off by one, and put a letter among the downloads.
    private func byName(_ decision: Decision) -> Decision {
        guard case .action(.drag(let from, let to)) = decision, let screen, let file = screen.file(at: from) else { return decision }
        guard case .element = from, case .element = to else {
            let onto = screen.file(at: to).map { "e\(screen.number(of: $0))" } ?? "the folder's id"
            return .reject("files are not dragged by coordinates, which are easily off by a row. What you pointed at is drag_element with \"id\": \"e\(screen.number(of: file))\", \"to\": \"\(onto)\". Check that these are the ones you mean, and call that")
        }
        return decision
    }

    /// One of our own tools, or nil if the name is not ours.
    func ours(_ name: String, _ args: JSON) throws -> [Decision]? {
        switch name {
        case "click_element": return [.action(try click(element(args), args))]
        case "click_at": return [.action(try click(point(args["x"], args["y"]), args))]
        case "hover_at": return [.action(.hover(try point(args["x"], args["y"])))]
        case "drag": return [.action(.drag(from: try point(args["from_x"], args["from_y"]), to: try point(args["to_x"], args["to_y"])))]
        case "drag_element":
            let from = try element(args), to = try element(args, "to")
            if let first = screen?.file(at: from) { return try files(first, and: args["with"]?.string ?? "", to: to) }
            // Across a sheet this means "select from here to there". A real drag moves things in some places, such as the
            // header of a pivot table, which lost its rows that way.
            guard let a = cell(from), let b = cell(to), a.id != b.id else { return [.action(.drag(from: from, to: to))] }
            return (a.isFocused ? [] : [.action(.click(from))]) + [.action(.click(to, modifiers: .shift))]
        case "scroll_element": return [try scroll(element(args), args)]
        case "scroll_at": return [try scroll(point(args["x"], args["y"]), args)]
        case "type_into": return try typing(text(args, "text"), into: args["id"].flatMap { $0 == .null || $0 == "" ? nil : $0 } == nil ? nil : element(args))
        case "set_value":
            guard case .element(let id) = try element(args) else { return nil }
            return [.action(.setValue(id, try text(args, "text")))]
        case "press_key": return try keys(text(args, "keys"))
        case "open_app": return [.action(.openApp(try text(args, "name")))]
        case "open_url":
            let address = try text(args, "url")
            guard let url = URL(string: address), url.scheme != nil else { throw Problem("\"\(ScreenText.clean(address, limit: 100))\" is not a full address") }
            return [.action(.openURL(url))]
        case "wait": return [try wait(seconds: args["seconds"]?.number ?? 1)]
        case "look": return [.look]
        case "draw": return try drawing(args)
        case "finish": return [.finish(try text(args, "summary"))]
        default: return nil
        }
    }

    private func drawing(_ args: JSON) throws -> [Decision] {
        let color = args["color"]?.string.flatMap { $0.isEmpty ? nil : $0 }, name = try text(args, "shape")
        if name == "clear" { return [.show(.erase)] }
        guard let shape = Mark.Shape(rawValue: name) else { throw Problem("unknown shape") }
        var out: [Decision] = []
        if let color {
            guard let color = Mark.Color(rawValue: color) else { throw Problem("unknown color") }
            out.append(.show(.color(color)))
        }
        let words = ScreenText.clean(args["text"]?.string ?? "", limit: 400)
        if shape == .line {
            let points = try (args["points"]?.string ?? "").split(separator: " ").prefix(200).map { pair in
                let xy = pair.split(separator: ",").map { Double($0) }
                guard xy.count == 2, let x = xy[0], let y = xy[1], case .point(let p) = try point(.double(x), .double(y)) else { throw Problem("points must be pairs such as 10,20 30,40") }
                return p
            }
            guard points.count > 1 else { throw Problem("a line needs at least two points") }
            return out + [.show(.line(points))]
        }
        let isAnchored = args["id"].map { $0 != .null && $0 != "" } ?? false
        guard isAnchored || shape == .bubble || shape == .badge else { throw Problem("\(name) needs the id of an element") }
        guard !words.isEmpty || shape != .bubble && shape != .badge else { throw Problem("\(name) needs text") }
        return out + [.show(.mark(shape, at: isAnchored ? try element(args) : nil, text: words, number: args["number"]?.int))]
    }

    // MARK: Parts, shared with the providers' own tools

    func text(_ args: JSON, _ name: String) throws -> String {
        guard let s = args[name]?.string else { throw Problem("\(name) is missing") }
        return s
    }

    /// Only an element of this very screen. Ids of older screens mean something else by now.
    func element(_ args: JSON, _ name: String = "id") throws -> Target {
        let raw = args[name]?.string ?? args[name]?.int.map(String.init) ?? ""
        guard let screen, let number = Int(raw.hasPrefix("e") ? String(raw.dropFirst()) : raw), let e = screen.element(numbered: number) else {
            throw Problem("there is no element \"\(ScreenText.clean(raw, limit: 20))\" on the newest screen")
        }
        return .element(e.id)
    }

    /// Finder takes along whatever is chosen. So first exactly the named ones are chosen, unless they are already.
    private func files(_ first: UIElement, and others: String, to: Target) throws -> [Decision] {
        guard let screen else { return [] }
        var named = [first]
        for id in others.split(whereSeparator: { $0 == " " || $0 == "," }) {
            guard let file = screen.file(at: try element(["with": .string(String(id))], "with")) else { throw Problem("\(ScreenText.clean(String(id), limit: 20)) is no file or folder in the list") }
            if !named.contains(where: { $0.id == file.id }) { named.append(file) }
        }
        guard !named.contains(where: { $0.id == screen.file(at: to)?.id }) else { throw Problem("a folder cannot go into itself") }
        // In columns, the folders on the way are chosen as well, each in a list of its own.
        let chosen = screen.elements.filter { $0.isSelected && screen.file(at: .element($0.id))?.id == $0.id && Self.place($0) == Self.place(first) }.map(\.id)
        let drag = Decision.action(.drag(from: .element(first.id), to: to))
        if Set(chosen) == Set(named.map(\.id)) || named.count == 1 && !chosen.contains(first.id) { return [drag] }
        if named.count == 1, chosen.count > 1, chosen.contains(first.id) {
            let others = screen.elements.filter { chosen.contains($0.id) && $0.id != first.id }
            // Who selects three files and drags one means all three. But a folder among them once went along into another by accident.
            guard others.contains(where: { if case .folder? = $0.entry { true } else { false } }) else { return [drag] }
            let more = others.prefix(40).map { "e\(screen.number(of: $0))" }.joined(separator: " ")
            throw Problem("a folder is selected too, and would travel along. Say which ones travel: pass \"with\": \"\(more)\" for all of them, or click the one alone first")
        }
        // A click on the only chosen name would begin to rename it.
        let start: [Decision] = chosen == [first.id] ? [] : [.action(.click(.element(first.id)))]
        return start + named.dropFirst().map { .action(.click(.element($0.id), modifiers: .command)) } + [drag]
    }

    private static func place(_ e: UIElement) -> String? {
        switch e.entry {
        case .file(let place), .folder(let place): place
        case .sidebar, nil: nil
        }
    }

    /// A cell of a spreadsheet, known by its address.
    private func cell(_ target: Target) -> UIElement? {
        screen?.element(for: target).flatMap { $0.label.wholeMatch(of: #/\$?[A-Z]{1,3}\$?[0-9]{1,7}/#) != nil && ["TextField", "Cell", "StaticText"].contains($0.role) ? $0 : nil }
    }

    func point(_ x: JSON?, _ y: JSON?) throws -> Target {
        guard let convention else { throw Problem("points cannot be used with this model, only element ids") }
        guard let viewport = screen?.screenshot?.viewport else { throw Problem("there is no screenshot to point at, only element ids can be used") }
        guard let x = x?.number, let y = y?.number else { throw Problem("the coordinates are missing or not numbers") }
        do {
            return .point(try viewport.resolve(x: x, y: y, convention: convention))
        } catch { throw Problem("(\(x), \(y)) is outside the screenshot") }
    }

    func click(_ target: Target, _ args: JSON) throws -> Action {
        guard let button = MouseButton(rawValue: args["button"]?.string ?? "left") else { throw Problem("unknown mouse button") }
        let count = args["count"].map { $0.int ?? 0 } ?? 1
        guard (1...3).contains(count) else { throw Problem("count must be 1, 2 or 3") }
        return .click(target, button: button, count: count, modifiers: try modifiers(args["modifiers"]?.string))
    }

    func modifiers(_ combo: String?) throws -> Modifiers {
        guard let combo, !combo.isEmpty else { return [] }
        guard let found = KeyCombo.modifiers(combo) else { throw Problem("unknown modifier in \"\(ScreenText.clean(combo, limit: 40))\"") }
        return found
    }

    func scroll(_ target: Target, _ args: JSON) throws -> Decision {
        let amount = args["pixels"]?.number ?? 400
        guard amount > 0, amount <= 20_000 else { throw Problem("cannot scroll that far") }
        return try scroll(target, args["direction"]?.string, by: amount)
    }

    func scroll(_ target: Target, _ direction: String?, by amount: Double) throws -> Decision {
        switch direction {
        case "up": .action(.scroll(target, dx: 0, dy: -amount))
        case "down": .action(.scroll(target, dx: 0, dy: amount))
        case "left": .action(.scroll(target, dx: -amount, dy: 0))
        case "right": .action(.scroll(target, dx: amount, dy: 0))
        default: throw Problem("direction must be up, down, left or right")
        }
    }

    /// A line break at the end is meant as the Return key, which the policy judges more strictly than
    /// text and whose effect can be checked.
    func typing(_ text: String, into target: Target?) throws -> [Decision] {
        guard !text.isEmpty else { throw Problem("the text is empty") }
        guard text.last == "\n" else { return [.action(.type(text, into: target))] }
        let rest = String(text.dropLast())
        return (rest.isEmpty ? [] : [.action(.type(rest, into: target))]) + [.action(.key(.enter))]
    }

    func keys(_ combo: String, times: Int = 1) throws -> [Decision] {
        guard (1...30).contains(times) else { throw Problem("a key can be repeated at most 30 times") }
        guard let (key, held) = KeyCombo.parse(combo) else { throw Problem("unknown key \"\(ScreenText.clean(combo, limit: 40))\"") }
        return Array(repeating: .action(.key(key, modifiers: held)), count: times)
    }

    func wait(seconds: Double) throws -> Decision {
        guard seconds >= 0, seconds <= 30 else { throw Problem("wait at most 30 seconds") }
        return .action(.wait(milliseconds: Int(seconds * 1000)))
    }
}
