import Foundation
import Testing
@testable import OpenDiveCore

/// What the review of P2-B found.
@Suite struct MarksReviewTests {
    typealias R = Rect<ScreenSpace>
    typealias T = MarkTrackerTests

    /// Large windows are never read completely. That a control was not read says nothing, but that another one stands
    /// where it was says enough.
    @Test func aPartialReadingThatShowsAnotherControlThereHidesTheMark() {
        var t = T.circled("Save"), other = T.screen(1, isPartial: true)
        let i = other.elements.firstIndex { $0.label == "Save" }!
        other.elements[i].label = "Delete"
        t.look(other, at: T.at(1))
        #expect(t.marks == [], "it would point at Delete")
        // What was around it before is no replacement.
        t = T.circled("Save")
        var group = T.screen(0.5), later = T.screen(1, hasSave: false, isPartial: true)
        for s in 0..<2 {
            let e = UIElement(id: ElementID(generation: s == 0 ? group.generation : later.generation, index: 90), role: "Group", label: "Form", frame: R(x: 0, y: 200, width: 190, height: 200))
            if s == 0 { group.elements.append(e) } else { later.elements.append(e) }
        }
        t.look(group, at: T.at(0.5))
        t.look(later, at: T.at(1))
        #expect(t.marks.count == 1)
    }

    /// Rows that stand close: the X of the lower one must not take the click meant for the upper one.
    @Test func theXIsNotOverTheTargetOfAnotherMark() {
        let rows = (0..<4).map { R(x: 300, y: 200 + Double($0) * 28, width: 200, height: 22) }
        let l = OverlayLayoutTests.layout(rows.enumerated().map { Mark(id: $0 + 1, shape: .box, frame: $1) })
        for item in l.items {
            let c = item.outline!, p = Point<ScreenSpace>(x: c.maxX + 2, y: c.minY - 2)
            guard l.item(at: p)?.id == item.id, let x = l.button(for: item, pointer: p, on: OverlayLayoutTests.one) else { continue }
            for (i, r) in rows.enumerated() { #expect(x.intersection(r) == nil, "the X of \(item.id) is over \(i + 1)") }
        }
    }

    @Test func theXStaysOnTheScreen() throws {
        let whole = OverlayLayoutTests.one.displays[0].frame
        // The second is a menu: above it there is nothing.
        for corner in [R(x: 1_240, y: 100, width: 40, height: 20), R(x: 100, y: 0, width: 60, height: 24), R(x: 1_240, y: 780, width: 40, height: 20)] {
            let l = OverlayLayoutTests.layout([Mark(id: 1, shape: .box, frame: corner)]), outline = try #require(l.items[0].outline)
            let x = try #require(l.button(for: l.items[0], pointer: Point(x: outline.maxX - 1, y: outline.minY + 1), on: OverlayLayoutTests.one))
            #expect(whole.contains(x), "\(x)")
        }
    }
}
