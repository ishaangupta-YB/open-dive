import Foundation
import Testing
@testable import OpenDiveCore

@Suite struct OverlayLayoutTests {
    typealias R = Rect<ScreenSpace>
    /// 7 by 18 a letter and line, up to 300 wide, with 10 around it.
    static func measure(_ text: String, _ style: OverlayLayout.Style, _ number: Int?) -> Size {
        let width = Double(text.count * 7 + (number == nil ? 0 : 26)), lines = (width / 300).rounded(.up)
        return Size(width: min(width, 300) + 20, height: max(lines, 1) * 18 + 16)
    }
    static let one = ScreenLayout([.init(id: 1, frame: R(x: 0, y: 0, width: 1280, height: 800), usable: R(x: 0, y: 25, width: 1280, height: 705))])
    /// The second display is up and to the left of the main one, the third below it.
    static let three = ScreenLayout([one.displays[0], .init(id: 2, frame: R(x: -1920, y: -300, width: 1920, height: 1080)), .init(id: 3, frame: R(x: 200, y: 800, width: 1024, height: 768))])

    static func layout(_ marks: [Mark], reply: String? = nil, cursor: Point<ScreenSpace>? = nil, on screens: ScreenLayout = one, keepClear: [R] = [], after old: OverlayLayout = .init()) -> OverlayLayout {
        OverlayLayout(marks: marks, reply: reply.map { .init(text: $0, color: .blue) }, cursor: cursor, on: screens, keepClear: keepClear, after: old, measure: measure)
    }

    @Test func windowCoordinatesConvertOnEveryDisplay() throws {
        typealias W = Rect<WindowSpace>
        // As AppKit gives them: the main display is not the first here, one is above left of it and one below.
        let all: [(id: UInt32, frame: W, usable: W)] = [
            (2, W(x: -1920, y: 20, width: 1920, height: 1080), W(x: -1920, y: 20, width: 1920, height: 1055)),
            (1, W(x: 0, y: 0, width: 1280, height: 800), W(x: 0, y: 70, width: 1280, height: 705)),
            (3, W(x: 200, y: -768, width: 1024, height: 768), W(x: 200, y: -768, width: 1024, height: 768)),
        ]
        let screens = try #require(ScreenLayout(all))
        #expect(screens.displays == [.init(id: 1, frame: R(x: 0, y: 0, width: 1280, height: 800), usable: R(x: 0, y: 25, width: 1280, height: 705)),
                                     .init(id: 2, frame: R(x: -1920, y: -300, width: 1920, height: 1080), usable: R(x: -1920, y: -275, width: 1920, height: 1055)),
                                     .init(id: 3, frame: R(x: 200, y: 800, width: 1024, height: 768))])
        for (display, given) in zip(screens.displays, [all[1], all[0], all[2]]) {
            #expect(screens.window(display.frame) == given.frame && screens.screen(given.frame) == display.frame)
        }
        #expect(screens.screen(Point<WindowSpace>(x: -5, y: 1000)) == Point(x: -5, y: -200))
        #expect(ScreenLayout([]) == nil)
    }

    @Test func everyColourIsReadable() {
        for color in Mark.Color.allCases { #expect(color.paint.fill.contrast(with: color.paint.ink) >= 4.5, "\(color)") }
        #expect(Paint.agent.fill.contrast(with: Paint.agent.ink) >= 4.5)
        #expect(abs(Paint.light.contrast(with: .init(0)) - 21) < 0.01)
    }

    /// Any target anywhere, with words of any length.
    @Test func wordsAreNeverOverTheirTargetNorOffTheScreen() async throws {
        var random = Seeded(state: 7)
        for round in 0..<1_500 {
            if round % 20 == 0 { await Task.yield() } // other tests measure how fast a stop is
            let screens = round % 2 == 0 ? Self.one : Self.three, display = screens.displays.randomElement(using: &random)!
            let w = Double.random(in: 4...600, using: &random), h = Double.random(in: 4...300, using: &random)
            let target = R(x: .random(in: display.frame.minX - w / 2...display.frame.maxX - w / 2, using: &random), y: .random(in: display.frame.minY - h / 2...display.frame.maxY - h / 2, using: &random), width: w, height: h)
            let shape = Mark.Shape.allCases.filter { $0 != .line }.randomElement(using: &random)!, text = String(repeating: "word ", count: .random(in: 1...50, using: &random))
            let layout = Self.layout([Mark(id: 1, shape: shape, text: text, number: shape == .step ? 3 : nil, frame: target)], reply: text, cursor: target.center, on: screens)
            let item = layout.items[0], box = try #require(item.box), reply = try #require(layout.items.last?.box), on = try #require(screens.display(showing: target))
            #expect(box.intersection(target) == nil && on.usable.contains(box), "\(shape) \(target) \(box)")
            #expect(!reply.contains(target.center) && screens.displays.contains { $0.usable.contains(reply) }, "\(target) \(reply)")
            if let outline = item.outline { #expect(on.frame.contains(outline)) }
            if let link = item.link { #expect(!target.grown(by: -1).contains(link.to) && link.length > 0, "\(shape) \(target) \(link) \(item.box!)") }
        }
    }

    @Test func wordsKeepOutOfEachOthersWay() {
        let rows = (0..<6).map { R(x: 300, y: 200 + Double($0) * 40, width: 200, height: 24) }
        let steps = rows.enumerated().map { Mark(id: $0 + 1, shape: .step, text: "Do number \($0)", number: $0 + 1, frame: $1) }
        let bar = R(x: 380, y: 25, width: 520, height: 60)
        let layout = Self.layout(steps + [Mark(id: 9, shape: .bubble, text: "Fill these in from top to bottom", frame: rows[0])], reply: "Here is how it works", cursor: rows[5].center, keepClear: [bar])
        let boxes = layout.items.compactMap(\.box)
        #expect(boxes.count == 8)
        for (i, a) in boxes.enumerated() {
            for b in boxes[(i + 1)...] + rows + [bar] { #expect(a.intersection(b) == nil, "\(i): \(a) \(b)") }
        }
    }

    @Test func aBubbleStaysOnItsSideWhileItGrowsAndMoves() throws {
        var old = OverlayLayout(), y = 400.0, bottoms: Set<Double> = []
        for length in 1...60 {
            old = Self.layout([], reply: String(repeating: "word ", count: length), cursor: Point(x: 600, y: 400), after: old)
            bottoms.insert(try #require(old.items[0].box).maxY.rounded())
        }
        #expect(bottoms == Set([362.0]), "\(bottoms)")
        // It started below because the bar was there, and does not jump when the bar goes.
        var words = Self.layout([Mark(id: 1, shape: .bubble, text: "Here", frame: R(x: 600, y: y, width: 80, height: 20))], keepClear: [R(x: 500, y: 300, width: 400, height: 100)])
        #expect(try #require(words.items[0].box).minY == y + 36)
        while y > 200 {
            y -= 13
            words = Self.layout([Mark(id: 1, shape: .bubble, text: "Here", frame: R(x: 600, y: y, width: 80, height: 20))], after: words)
            #expect(try #require(words.items[0].box).minY == y + 36)
        }
    }

    @Test func aTargetThatFillsTheScreenIsHiddenAsLittleAsPossible() throws {
        let item = Self.layout([Mark(id: 1, shape: .box, text: "The whole window", frame: R(x: 0, y: 25, width: 1280, height: 705))]).items[0], box = try #require(item.box)
        #expect(Self.one.displays[0].usable.contains(box) && box.maxX == 1272 && box.maxY == 722)
        #expect(item.link == nil)
    }

    @Test func scoresAndWordsWithoutATargetStack() {
        let marks = [Mark(id: 1, shape: .badge, text: "0 : 1"), Mark(id: 2, shape: .badge, text: "Round 2"), Mark(id: 3, shape: .bubble, text: "Your turn"), Mark(id: 4, shape: .bubble, text: "Think")]
        let layout = Self.layout(marks, cursor: Point(x: -500, y: 100), on: Self.three), boxes = layout.items.compactMap(\.box)
        #expect(boxes.map(\.maxX) == [-16, -16, boxes[2].maxX, boxes[3].maxX])
        #expect(boxes[0].maxY < boxes[1].minY && boxes[3].maxY < boxes[2].minY)
        #expect(boxes.allSatisfy { Self.three.displays[1].frame.contains($0) }, "where the agent works")
    }

    @Test func aMarkOffEveryScreenIsLeftOut() {
        #expect(Self.layout([Mark(id: 1, shape: .circle, frame: R(x: 5_000, y: 0, width: 10, height: 10))]).items == [])
    }

    @Test func onlyTheEndOfALongReplyIsShownAndItsStartRestsWhileItGrows() {
        #expect(OverlayLayout.newest("Short\nand sweet") == "Short and sweet")
        let words = (0..<200).map { "w\($0)" }
        var starts: Set<Substring> = []
        for n in 1...200 {
            let shown = OverlayLayout.newest(words[..<n].joined(separator: " "))
            #expect(shown.count <= 321 && shown.hasSuffix("w\(n - 1)"))
            starts.insert(shown.split(separator: " ")[0])
        }
        #expect(starts.count <= 6, "\(starts)")
    }

    @Test func theXIsAtTheCornerButNeverUnderThePointerNorOverTheTarget() async throws {
        let target = R(x: 600, y: 400, width: 80, height: 24)
        for shape in Mark.Shape.allCases where shape != .line {
            for text in ["", "Press this"] where !(text.isEmpty && (shape == .bubble || shape == .badge)) {
                let layout = Self.layout([Mark(id: 1, shape: shape, text: text, number: 1, frame: target)]), item = layout.items[0]
                var found = 0
                for x in stride(from: 400.0, to: 900, by: 4) {
                    await Task.yield()
                    for y in stride(from: 250.0, to: 550, by: 4) {
                        let p = Point<ScreenSpace>(x: x, y: y)
                        guard layout.item(at: p) != nil else { continue }
                        #expect(!target.contains(p), "\(shape): the pointer is on its way to the button")
                        found += 1
                        let button = try #require(layout.button(for: item, pointer: p, on: Self.one))
                        #expect(!button.contains(p) && button.intersection(target) == nil, "\(shape) \(p) \(button)")
                    }
                }
                #expect(found > 20, "\(shape) \(text)")
            }
        }
        let bubble = Self.layout([], reply: "Hello", cursor: Point(x: 600, y: 400))
        #expect(bubble.item(at: try #require(bubble.items[0].box).center)?.id == OverlayLayout.replyID)
        #expect(bubble.item(at: Point(x: 600, y: 400)) == nil)
    }
}

/// The same numbers every time.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
