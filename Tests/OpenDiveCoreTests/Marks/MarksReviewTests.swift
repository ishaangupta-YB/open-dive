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
}
