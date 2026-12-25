import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveModels

@Suite struct ToolTests {
    /// A window at an offset, shown at half its size, so that mixed-up spaces give wrong numbers.
    private static let screen: Snapshot = {
        let viewport = Viewport(screen: Rect(x: 100, y: 200, width: 1600, height: 1000), image: Size(width: 800, height: 500))!
        return notes(3, screenshot: Screenshot(data: Data([1]), mimeType: "image/png", viewport: viewport))
    }()
    private func decode(_ name: String, _ args: JSON, _ convention: CoordinateConvention? = .imagePixels, on screen: Snapshot = screen) -> [Decision] {
        let decoder = ToolDecoder(screen: screen, convention: convention)
        return decoder.decode { try $0.ours(name, args) ?? [] }
    }
    private func at(_ x: Double, _ y: Double) -> Target { .point(Point(x: x, y: y)) }
    private let e2 = Target.element(ElementID(generation: 3, index: 2))

    @Test func everyToolDecodes() {
        #expect(decode("click_element", ["id": "e2", "count": 2, "button": "right", "modifiers": "cmd+shift"]) == [.action(.click(e2, button: .right, count: 2, modifiers: [.command, .shift]))])
        #expect(decode("click_at", ["x": 400, "y": 250]) == [.action(.click(at(900, 700)))])
        #expect(decode("hover_at", ["x": 0, "y": 0]) == [.action(.hover(at(100, 200)))])
        #expect(decode("drag", ["from_x": 0, "from_y": 0, "to_x": 400, "to_y": 250]) == [.action(.drag(from: at(100, 200), to: at(900, 700)))])
        #expect(decode("drag_element", ["id": "e2", "to": "e1"]) == [.action(.drag(from: e2, to: .element(ElementID(generation: 3, index: 1))))])
        #expect(decode("scroll_element", ["id": "e2", "direction": "down"]) == [.action(.scroll(e2, dx: 0, dy: 400))])
        #expect(decode("scroll_at", ["x": 0, "y": 0, "direction": "left", "pixels": 50]) == [.action(.scroll(at(100, 200), dx: -50, dy: 0))])
        #expect(decode("type_into", ["text": "hi"]) == [.action(.type("hi"))])
        #expect(decode("type_into", ["text": "hi", "id": ""]) == [.action(.type("hi"))])
        #expect(decode("type_into", ["text": "hi", "id": "e2"]) == [.action(.type("hi", into: e2))])
        #expect(decode("press_key", ["keys": "cmd+s"]) == [.action(.key(.character("s"), modifiers: .command))])
        #expect(decode("open_app", ["name": "Notes"]) == [.action(.openApp("Notes"))])
        #expect(decode("open_url", ["url": "https://example.com/a"]) == [.action(.openURL(URL(string: "https://example.com/a")!))])
        #expect(decode("wait", ["seconds": .double(1.5)]) == [.action(.wait(milliseconds: 1500))])
        #expect(decode("look", [:]) == [.look])
        #expect(decode("finish", ["summary": "ok"]) == [.finish("ok")])
    }

    @Test func aDragAcrossCellsSelectsThem() {
        func sheet(focus: Int) -> Snapshot {
            Snapshot(generation: 3, app: AppInfo(bundleID: "a", name: "A"), elements: ["A1", "B5", "Total"].enumerated().map { i, label in
                UIElement(id: ElementID(generation: 3, index: i), role: "TextField", label: label, isFocused: i == focus)
            })
        }
        func e(_ i: Int) -> Target { .element(ElementID(generation: 3, index: i)) }
        let toB5: [Decision] = [.action(.click(e(1), modifiers: .shift))]
        #expect(decode("drag_element", ["id": "e0", "to": "e1"], on: sheet(focus: 2)) == [.action(.click(e(0)))] + toB5)
        #expect(decode("drag_element", ["id": "e0", "to": "e1"], on: sheet(focus: 0)) == toB5, "clicking the chosen cell again would show no effect and end the batch")
        #expect(decode("drag_element", ["id": "e0", "to": "e2"], on: sheet(focus: 0)) == [.action(.drag(from: e(0), to: e(2)))])
    }

    /// Showing is never an action, whatever the arguments say.
    @Test func drawingChangesNothing() {
        #expect(decode("draw", ["shape": "arrow", "id": "e2", "text": "here"]) == [.show(.mark(.arrow, at: e2, text: "here"))])
        #expect(decode("draw", ["shape": "step", "id": "e2", "number": 3, "color": "green"]) == [.show(.color(.green)), .show(.mark(.step, at: e2, text: "", number: 3))])
        #expect(decode("draw", ["shape": "badge", "text": "2 : 1"]) == [.show(.mark(.badge, at: nil, text: "2 : 1"))])
        #expect(decode("draw", ["shape": "line", "points": "0,0 400,250"]) == [.show(.line([Point(x: 100, y: 200), Point(x: 900, y: 700)]))])
        #expect(decode("draw", ["shape": "clear"]) == [.show(.erase)])
        for bad in [["shape": "star"], ["shape": "circle"], ["shape": "bubble"], ["shape": "line", "points": "0,0"], ["shape": "line", "points": "0,0 9000,1"], ["shape": "box", "id": "e99"], ["shape": "box", "id": "e2", "color": "mauve"]] as [JSON] {
            guard case .reject? = decode("draw", bad).first else { Issue.record("accepted \(bad)"); continue }
        }
    }

    /// Return must reach the policy as a key, not hidden at the end of a text.
    @Test func aLineBreakAtTheEndIsTheReturnKey() {
        #expect(decode("type_into", ["text": "penguin\n", "id": "e2"]) == [.action(.type("penguin", into: e2)), .action(.key(.enter))])
        #expect(decode("type_into", ["text": "\n"]) == [.action(.key(.enter))])
        #expect(decode("type_into", ["text": "a\nb"]) == [.action(.type("a\nb"))])
    }

    @Test func pointsAreNeverGuessed() {
        func isRejected(_ d: [Decision]) -> Bool { if case .reject = d.first, d.count == 1 { true } else { false } }
        for (x, y) in [(801, 10), (-1, 10), (10, 501)] as [(Int, Int)] { #expect(isRejected(decode("click_at", ["x": .int(x), "y": .int(y)]))) }
        #expect(isRejected(decode("click_at", ["x": 10])))
        #expect(isRejected(decode("click_at", ["x": 10, "y": "ten"])))
        #expect(isRejected(decode("click_at", ["x": 10, "y": 10], nil)), "not calibrated")
        #expect(isRejected(decode("click_at", ["x": 10, "y": 10], on: notes(3))), "no picture")
        #expect(decode("click_at", ["x": 500, "y": 500], .normalized(max: 1000)) == [.action(.click(at(900, 700)))])
        for count in [0, 4, -1] { #expect(isRejected(decode("click_element", ["id": "e2", "count": .int(count)]))) }
        for id in ["e99", "", "2x", "e-1"] { #expect(isRejected(decode("click_element", ["id": .string(id)]))) }
        #expect(isRejected(decode("press_key", ["keys": "cmd+nonsense"])) && isRejected(decode("press_key", ["keys": "hyper+a"])))
        #expect(isRejected(decode("wait", ["seconds": 4000])))
    }

    @Test(arguments: [
        ("Return", .enter, []), ("KP_Enter", .enter, []), ("ESC", .escape, []), ("BackSpace", .delete, []), ("Delete", .forwardDelete, []),
        ("Page_Down", .pageDown, []), ("ArrowUp", .up, []), ("super+Tab", .tab, .command), ("CTRL+ALT+f5", .function(5), [.control, .option]),
        ("cmd++", .character("+"), .command), ("shift+/", .character("/"), .shift), ("cmd+minus", .character("-"), .command), ("space", .space, []), ("A", .character("a"), []),
    ] as [(String, Key, Modifiers)]) func keysAreReadInEverySpelling(_ text: String, _ key: Key, _ modifiers: Modifiers) throws {
        let (k, m) = try #require(KeyCombo.parse(text))
        #expect(k == key && m == modifiers)
    }

    @Test func modelsThatCannotPointAreNotOfferedPoints() throws {
        func tools(_ points: CoordinateConvention?) -> String {
            let settings = ModelSettings(provider: .named("ollama")!, model: "x", points: points)
            return String(decoding: ChatFormat(settings: settings).body(for: [Exchange(screen: Self.screen)]).data, as: UTF8.self)
        }
        #expect(tools(.imagePixels).contains("click_at") && !tools(nil).contains("click_at"))
    }
}

/// What the providers' own computer tools can ask for, beyond the plain clicks in the recordings.
@Suite struct NativeToolTests {
    private let screen = notes(1, screenshot: Calibration.picture)
    private func events(_ format: Provider.Format, _ calls: [String]) throws -> [ModelEvent] {
        let settings = ModelSettings(provider: Provider(id: "t", name: "T", format: format, url: ""), model: "m", points: .imagePixels)
        var reader = format.make(settings).reader(for: [Exchange(screen: screen)]), all: [ModelEvent] = []
        for call in calls { all += try reader.read(Data(call.utf8)) }
        return all
    }
    private func at(_ x: Double, _ y: Double) -> Target { .point(Point(x: x, y: y)) }

    private func anthropic(_ calls: (String, String)...) throws -> [ModelEvent] {
        try events(.anthropic, calls.flatMap { name, input in
            [#"{"type":"content_block_start","content_block":{"type":"tool_use","id":"a","name":"\#(name)","toolset_name":"computer","input":{}}}"#,
             #"{"type":"content_block_delta","delta":{"type":"input_json_delta","partial_json":\#(String(decoding: JSON.string(input).data, as: UTF8.self))}}"#, #"{"type":"content_block_stop"}"#]
        })
    }

    @Test func anthropicMembers() throws {
        let blind = try anthropic(("mouse_move", #"{"coordinate":[10,20]}"#), ("left_click", "{}"))
        #expect(blind.actions == [.hover(at(10, 20))] && blind.rejections.count == 1, "a click that does not say where is never guessed")
        #expect(try anthropic(("mouse_move", #"{"coordinate":[10,20]}"#), ("scroll", #"{"scroll_direction":"down"}"#)).rejections.count == 1)
        #expect(try anthropic(("triple_click", #"{"coordinate":[10,20],"text":"super"}"#)).actions == [.click(at(10, 20), count: 3, modifiers: .command)])
        #expect(try anthropic(("left_click_drag", #"{"start_coordinate":[1,2],"coordinate":[3,4]}"#)).actions == [.drag(from: at(1, 2), to: at(3, 4))])
        #expect(try anthropic(("scroll", #"{"coordinate":[1,2],"scroll_direction":"up","scroll_amount":3}"#)).actions == [.scroll(at(1, 2), dx: 0, dy: -300)])
        #expect(try anthropic(("key", #"{"text":"Tab","repeat":3}"#)).actions == Array(repeating: .key(.tab), count: 3))
        #expect(try anthropic(("type", #"{"text":"hi\n"}"#)).actions == [.type("hi"), .key(.enter)])
        #expect(try anthropic(("screenshot", "{}")).contains(.look))
        #expect(try anthropic(("zoom", #"{"region":[0,0,1,1]}"#)).rejections.count == 1)
    }

    private func openAI(_ actions: String) throws -> [ModelEvent] {
        try events(.openAI, [#"{"type":"response.output_item.done","item":{"type":"computer_call","call_id":"c","status":"completed","actions":[\#(actions)]}}"#])
    }

    @Test func openAIActions() throws {
        #expect(try openAI(#"{"type":"click","button":"right","x":1,"y":2,"keys":["CMD"]},{"type":"double_click","x":3,"y":4,"keys":null}"#).actions
            == [.click(at(1, 2), button: .right, modifiers: .command), .click(at(3, 4), count: 2)])
        #expect(try openAI(#"{"type":"drag","path":[{"x":1,"y":2},{"x":5,"y":5},{"x":3,"y":4}]},{"type":"drag","path":[[1,2],[3,4]]}"#).actions == Array(repeating: .drag(from: at(1, 2), to: at(3, 4)), count: 2))
        #expect(try openAI(#"{"type":"scroll","x":1,"y":2,"scroll_x":0,"scroll_y":300},{"type":"keypress","keys":["CTRL","A"]},{"type":"type","text":"x"},{"type":"wait"}"#).actions
            == [.scroll(at(1, 2), dx: 0, dy: 300), .key(.character("a"), modifiers: .control), .type("x"), .wait(milliseconds: 1000)])
        #expect(try openAI("").contains(.look), "a call without actions asks for the screen")
        let broken = try openAI(#"{"type":"click","x":1,"y":2},{"type":"click","x":9999,"y":2},{"type":"type","text":"x"}"#)
        #expect(broken.actions == [.click(at(1, 2))] && broken.rejections.count == 1)
    }

    private func gemini(_ name: String, _ args: String) throws -> [ModelEvent] {
        try events(.gemini, [#"{"event_type":"step.start","step":{"type":"function_call","id":"c","name":"\#(name)","arguments":\#(args)}}"#, #"{"event_type":"step.stop"}"#])
    }

    @Test func geminiFunctions() throws {
        #expect(try gemini("click", #"{"x":500,"y":500,"intent":"i"}"#).actions == [.click(at(640, 400))])
        #expect(try gemini("type", #"{"text":"a","press_enter":true}"#).actions == [.type("a"), .key(.enter)])
        #expect(try gemini("hotkey", #"{"keys":["Command","Shift","s"]}"#).actions == [.key(.character("s"), modifiers: [.command, .shift])])
        #expect(try gemini("scroll", #"{"x":0,"y":0,"direction":"down"}"#).actions == [.scroll(at(0, 0), dx: 0, dy: 300)])
        #expect(try gemini("drag_and_drop", #"{"start_x":0,"start_y":0,"end_x":500,"end_y":500}"#).actions == [.drag(from: at(0, 0), to: at(640, 400))])
        #expect(try gemini("click", #"{"x":1,"y":1,"safety_decision":{"decision":"blocked"}}"#).rejections.count == 1)
    }
}
