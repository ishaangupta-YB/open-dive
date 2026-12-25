import Testing
@testable import OpenDiveCore

@Suite struct MarkTrackerTests {
    // #expect cannot call what changes a value.
    static func drawn(_ yes: Bool, _ note: Comment? = nil, at place: SourceLocation = #_sourceLocation) { #expect(yes, note, sourceLocation: place) }
    static func refused(_ yes: Bool, _ note: Comment? = nil, at place: SourceLocation = #_sourceLocation) { #expect(!yes, note, sourceLocation: place) }

    static let start = ContinuousClock.now
    static func at(_ seconds: Double) -> ContinuousClock.Instant { start + .seconds(seconds) }

    /// A list of rows with an Edit button each, a lone Save button below, and a canvas on the right.
    static func screen(_ time: Double, rows: [String] = ["Ann", "Ben", "Cy"], x: Double = 0, y: Double = 0, hasSave: Bool = true, app: String = "a", title: String = "List", window: UInt32 = 7, isPartial: Bool = false) -> Snapshot {
        let generation = Int(time * 10) + 1
        var elements: [UIElement] = []
        func add(_ role: String, _ label: String, _ frame: Rect<ScreenSpace>) {
            elements.append(UIElement(id: ElementID(generation: generation, index: elements.count), role: role, label: label, frame: frame.moved(x: x, y: y)))
        }
        for (i, name) in rows.enumerated() {
            add("StaticText", name, Rect(x: 0, y: Double(i) * 30, width: 80, height: 20))
            add("Button", "Edit", Rect(x: 100, y: Double(i) * 30, width: 40, height: 20))
        }
        if hasSave { add("Button", "Save", Rect(x: 0, y: 300, width: 60, height: 24)) }
        add("Image", "Chart", Rect(x: 200, y: 0, width: 400, height: 400))
        return Snapshot(generation: generation, app: AppInfo(bundleID: app, name: app, windowTitle: title, processID: 1, windowID: window), elements: elements, isPartial: isPartial, takenAt: at(time))
    }
    static func target(_ label: String, _ nth: Int = 0, in s: Snapshot) -> Target { .element(s.elements.filter { $0.label == label }[nth].id) }

    /// A tracker with one circle on `label`, drawn at 0.
    static func circled(_ label: String, _ nth: Int = 0) -> MarkTracker {
        var t = MarkTracker()
        let s = screen(0)
        Self.drawn(t.draw(.mark(.circle, at: target(label, nth, in: s), text: ""), on: s, at: at(0)))
        return t
    }

    @Test func aMarkMovesWithItsTarget() {
        var t = Self.circled("Save")
        #expect(t.marks == [Mark(id: 1, shape: .circle, frame: Rect(x: 0, y: 300, width: 60, height: 24))])
        t.look(Self.screen(1, x: 50, y: -20), at: Self.at(1))
        #expect(t.marks == [Mark(id: 1, shape: .circle, frame: Rect(x: 50, y: 280, width: 60, height: 24))])
        #expect(t.needsLooks)
    }

    /// A list scrolled by one row puts another person's button in exactly the same place.
    @Test func aMarkOnOneOfManyFollowsItsRowAndNotItsPlace() {
        var t = Self.circled("Edit", 1)
        t.look(Self.screen(1, rows: ["Ben", "Cy", "Di"]), at: Self.at(1))
        #expect(t.marks.map(\.frame) == [Rect(x: 100, y: 0, width: 40, height: 20)])
        t.look(Self.screen(2, rows: ["Cy", "Di", "Eve"]), at: Self.at(2))
        #expect(t.marks == [])
        t.look(Self.screen(3, rows: ["Ann", "Ben", "Cy"]), at: Self.at(3))
        #expect(t.marks.map(\.frame) == [Rect(x: 100, y: 30, width: 40, height: 20)], "scrolled back")
    }

    static let gone = ["scrolled away": screen(1, hasSave: false), "another app": screen(1, app: "b"), "another page": screen(1, title: "Other page"), "another window": screen(1, window: 8)]
    @Test(arguments: gone.keys.sorted())
    func aMarkIsHiddenAtOnceAndForgottenLater(because why: String) {
        var t = Self.circled("Save")
        t.look(Self.gone[why]!, at: Self.at(1))
        #expect(t.marks == [] && t.needsLooks)
        #expect(t.nextExpiry == Self.at(31))
        var back = t
        back.look(Self.screen(20), at: Self.at(20))
        #expect(back.marks.map(\.id) == [1])
        t.expire(at: Self.at(30.9))
        #expect(t.needsLooks)
        t.expire(at: Self.at(31))
        #expect(!t.needsLooks && t.nextExpiry == nil)
        t.look(Self.screen(32), at: Self.at(32))
        #expect(t.marks == [])
    }

    @Test func anotherControlInTheSamePlaceIsNotTheTarget() {
        var t = Self.circled("Save"), other = Self.screen(1)
        let i = other.elements.firstIndex { $0.label == "Save" }!
        other.elements[i].label = "Delete"
        t.look(other, at: Self.at(1))
        #expect(t.marks == [])
    }

    @Test func aPartialReadingProvesNothingButAnotherWindowDoes() {
        var t = Self.circled("Save")
        t.look(Self.screen(1, hasSave: false, isPartial: true), at: Self.at(1))
        #expect(t.marks.count == 1)
        t.look(Self.screen(2, hasSave: false, app: "b", isPartial: true), at: Self.at(2))
        #expect(t.marks == [])
    }

    @Test func olderScreensAreIgnoredAndDrawingsOnThemCatchUp() {
        var t = Self.circled("Save")
        let old = Self.screen(1)
        t.look(Self.screen(2, x: 50), at: Self.at(2))
        t.look(old, at: Self.at(2))
        #expect(t.marks[0].frame?.minX == 50)
        Self.drawn(t.draw(.mark(.box, at: Self.target("Ann", in: old), text: ""), on: old, at: Self.at(2)))
        #expect(t.marks.map { $0.frame?.minX } == [50, 50])
    }

    @Test func aPointMeansTheControlUnderItAndASpotOnACanvas() {
        var t = MarkTracker()
        let s = Self.screen(0)
        Self.drawn(t.draw(.mark(.arrow, at: .point(Point(x: 30, y: 310)), text: ""), on: s, at: Self.at(0)))
        Self.drawn(t.draw(.mark(.circle, at: .point(Point(x: 300, y: 100)), text: ""), on: s, at: Self.at(0)))
        Self.drawn(t.draw(.mark(.box, at: .point(Point(x: 900, y: 900)), text: ""), on: s, at: Self.at(0)))
        #expect(t.marks.map(\.frame) == [Rect(x: 0, y: 300, width: 60, height: 24), Rect(x: 280, y: 80, width: 40, height: 40), Rect(x: 880, y: 880, width: 40, height: 40)])
        t.look(Self.screen(1, x: 10, y: 5), at: Self.at(1))
        #expect(t.marks.map(\.frame) == [Rect(x: 10, y: 305, width: 60, height: 24), Rect(x: 290, y: 85, width: 40, height: 40), Rect(x: 880, y: 880, width: 40, height: 40)])
        t.expire(at: Self.at(20))
        #expect(t.marks.map(\.shape) == [.arrow], "what is on a canvas may have changed without a trace")
    }

    @Test func aLineMovesWithWhatItSurrounds() {
        var t = MarkTracker()
        let s = Self.screen(0), loop = [Point<ScreenSpace>(x: -5, y: 295), Point(x: 65, y: 295), Point(x: 65, y: 330), Point(x: -5, y: 330)]
        Self.drawn(t.draw(.line(loop + [Point(x: .nan, y: 0)]), on: s, at: Self.at(0)))
        t.look(Self.screen(1, x: 7, y: -3), at: Self.at(1))
        #expect(t.marks[0].points == loop.map { Point(x: $0.x + 7, y: $0.y - 3) })
        #expect(t.marks[0].frame == Rect(x: 2, y: 292, width: 70, height: 35))
        Self.refused(t.draw(.line([Point(x: 1, y: 1)]), on: s, at: Self.at(1)))
    }

    @Test func nothingIsDrawnWithoutATarget() {
        var t = MarkTracker(), later = Self.screen(1)
        let s = Self.screen(0), save = Self.target("Save", in: s)
        later.elements.removeAll { $0.label == "Ann" }
        Self.refused(t.draw(.mark(.circle, at: save, text: ""), on: later, at: Self.at(1)), "an id from another screen")
        Self.refused(t.draw(.mark(.arrow, at: nil, text: ""), on: s, at: Self.at(1)))
        Self.refused(t.draw(.mark(.bubble, at: nil, text: "\u{200B} "), on: s, at: Self.at(1)))
        Self.refused(t.draw(.mark(.circle, at: .point(Point(x: .infinity, y: 0)), text: ""), on: s, at: Self.at(1)))
        #expect(t.marks == [])
    }

    @Test func bubblesLastAsLongAsTheyTakeToRead() {
        var t = MarkTracker()
        let s = Self.screen(0), long = String(repeating: "word ", count: 60)
        t.draw(.mark(.bubble, at: Self.target("Save", in: s), text: "Here"), on: s, at: Self.at(0))
        t.draw(.mark(.bubble, at: nil, text: long), on: s, at: Self.at(0))
        t.draw(.mark(.badge, at: nil, text: "3 : 2"), on: s, at: Self.at(0))
        #expect(t.nextExpiry == Self.at(0) + MarkTracker.readingTime("Here"))
        t.expire(at: Self.at(5))
        #expect(t.marks.map(\.shape) == [.bubble, .badge])
        t.expire(at: Self.at(46))
        #expect(t.marks.map(\.shape) == [.badge])
        t.expire(at: Self.at(300))
        #expect(t.marks == [])
    }

    @Test func drawingItAgainReplacesIt() {
        var t = MarkTracker()
        let s = Self.screen(0), save = Self.target("Save", in: s)
        t.draw(.mark(.badge, at: nil, text: "0 : 0"), on: s, at: Self.at(0))
        t.draw(.mark(.circle, at: save, text: ""), on: s, at: Self.at(0))
        t.draw(.mark(.step, at: save, text: "First"), on: s, at: Self.at(0))
        t.draw(.mark(.step, at: save, text: "Then"), on: s, at: Self.at(0))
        let next = Self.screen(1, x: 4)
        t.draw(.mark(.badge, at: nil, text: "0 : 1"), on: next, at: Self.at(1))
        t.draw(.mark(.circle, at: Self.target("Save", in: next), text: "Here"), on: next, at: Self.at(1))
        t.draw(.mark(.step, at: Self.target("Ann", in: next), text: "First", number: 1), on: next, at: Self.at(1))
        t.draw(.mark(.circle, at: Self.target("Ann", in: next), text: ""), on: next, at: Self.at(1))
        #expect(t.marks.map(\.id) == [1, 2, 3, 4, 8])
        #expect(t.marks.map(\.text) == ["0 : 1", "Here", "First", "Then", ""])
        #expect(t.marks.map(\.number) == [nil, nil, 1, 2, nil])
        #expect(t.marks[2].frame == Rect(x: 4, y: 0, width: 80, height: 20))
    }

    @Test func erasingColoursAndANewTask() {
        var t = Self.circled("Save")
        let s = Self.screen(0)
        t.draw(.color(.red), on: s, at: Self.at(0))
        t.draw(.mark(.box, at: Self.target("Ann", in: s), text: ""), on: s, at: Self.at(0))
        #expect(t.marks.map(\.color) == [.red, .red])
        t.erase(1)
        #expect(t.marks.map(\.id) == [2])
        t.draw(.erase, on: s, at: Self.at(0))
        #expect(t.marks == [] && !t.needsLooks)
        t.draw(.mark(.box, at: Self.target("Ann", in: s), text: ""), on: s, at: Self.at(0))
        t.startTask()
        #expect(t.marks == [])
        t.draw(.mark(.box, at: Self.target("Ann", in: s), text: ""), on: s, at: Self.at(0))
        #expect(t.marks.map(\.color) == [.red] && t.marks[0].id == 4, "a late click on an old X must not hit a new mark")
        t.erase(nil)
        #expect(t.marks == [])
    }

    @Test func textIsCleanedAndNothingPilesUp() {
        var t = MarkTracker()
        let s = Self.screen(0)
        t.draw(.mark(.bubble, at: nil, text: "one\ntwo\u{202E}" + String(repeating: "x", count: 900)), on: s, at: Self.at(0))
        #expect(t.marks[0].text.hasPrefix("one twox") && t.marks[0].text.count == 401)
        for x in 0..<100 { t.draw(.line([Point(x: Double(x), y: 0), Point(x: 0, y: 9)]), on: s, at: Self.at(0)) }
        #expect(t.marks.count == MarkTracker.most)
    }

    /// Four times a second, beside everything else: a long list of buttons that all look alike.
    @Test func lookingIsCheap() {
        let rows = (0..<150).map { "Person \($0)" }, first = Self.screen(0, rows: rows)
        var t = MarkTracker()
        for i in 0..<12 { t.draw(.mark(.circle, at: Self.target("Edit", i * 12, in: first), text: ""), on: first, at: Self.at(0)) }
        func time(_ screen: Snapshot, _ at: Double) -> Duration {
            let start = ContinuousClock.now
            t.look(screen, at: Self.at(at))
            return ContinuousClock.now - start
        }
        let unchanged = time(Self.screen(1, rows: rows), 1), moved = time(Self.screen(2, rows: rows, y: -300), 2)
        print("METRIC look_12_marks_300_elements unchanged=\(unchanged) moved=\(moved)")
        #expect(t.marks.count == 12 && t.marks[1].frame?.minY == 60)
        #expect(unchanged < .milliseconds(20))
        t.look(Self.screen(3, rows: ["Ann"] + rows, y: -300), at: Self.at(3))
        let tops: [Double?] = t.marks.map { $0.frame?.minY }, expected: [Double?] = (0..<12).map { (i: Int) -> Double? in Double(i * 360 - 270) }
        #expect(tops == expected, "the short way must not lose the row")
    }
}
