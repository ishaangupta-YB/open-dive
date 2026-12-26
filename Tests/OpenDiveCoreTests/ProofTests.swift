import OpenDiveTestKit
import Testing
@testable import OpenDiveCore

/// The one rule for "is this still the control we decided on?", as every driver uses it.
@Suite struct ProofTests {
    static func screen(_ rows: [String], shiftedBy dy: Double = 0) -> Snapshot {
        Snapshot(generation: 1, app: AppInfo(bundleID: "a", name: "A"), elements: rows.enumerated().flatMap { i, name -> [UIElement] in
            let y = Double(i) * 30 + dy
            return [UIElement(id: ElementID(generation: 1, index: i * 2), role: "StaticText", label: name, frame: Rect(x: 0, y: y, width: 80, height: 20)),
                    UIElement(id: ElementID(generation: 1, index: i * 2 + 1), role: "Button", label: "Edit", frame: Rect(x: 100, y: y, width: 40, height: 20))]
        })
    }
    static let list = screen(["Ann", "Ben", "Cy"])

    /// What a driver finds behind the same handles later. `change` works on the elements by index.
    static func later(_ change: (inout [Int: Look]) -> Void) -> (ElementID) -> Look? {
        var now = Dictionary(uniqueKeysWithValues: list.elements.map { ($0.id.index, Look($0)) })
        change(&now)
        return { [now] in now[$0.index] }
    }

    @Test func eachDifferenceHasItsOwnName() {
        let proof = Self.list.proof(of: Self.list.elements[3])
        #expect(proof.failure(looking: Self.later { _ in }) == nil)
        #expect(proof.failure(looking: Self.later { $0[3] = nil }) == .gone)
        #expect(proof.failure(looking: Self.later { $0[3]!.role = "Link" }) == .replaced("Link"))
        #expect(proof.failure(looking: Self.later { $0[3]!.label = "Delete" }) == .replaced("Button"))
        #expect(proof.failure(looking: Self.later { $0[3]!.isSecure = true }) == .secure)
        #expect(proof.failure(looking: Self.later { $0[3]!.isEnabled = false }) == .disabled)
        #expect(proof.failure(looking: Self.later { $0[2]!.label = "Eve" }) == .otherRow)
        #expect(proof.failure(looking: Self.later { $0[2] = nil }) == .otherRow)
        #expect(proof.failure(looking: Self.later { $0[0]!.label = "Eve" }) == nil, "another row is none of its business")
    }

    @Test func aPlaceMattersOnlyWhenACoordinateIsReused() {
        let proof = Self.list.proof(of: Self.list.elements[3])
        let moved = Self.later { $0[3]!.frame = Rect(x: 100, y: 60, width: 40, height: 20) }
        #expect(proof.failure(looking: moved) == nil)
        #expect(proof.failure(inPlace: true, looking: moved) == .moved)
        #expect(proof.failure(inPlace: true, looking: Self.later { $0[3]!.frame = Rect(x: 101, y: 31, width: 40, height: 20) }) == nil, "a rounding error is no move")
        #expect(proof.failure(inPlace: true, looking: Self.later { $0[3]!.frame = nil }) == .moved)
    }

    /// Asking about the row costs time in which the screen can change, so only look-alikes need it. A bare point
    /// names nothing, so there everything beside it counts.
    @Test func theRowCountsForLookAlikesAndForPoints() {
        var single = Self.list
        single.elements[3].label = "Archive"
        #expect(single.proof(of: single.elements[3]).facts.count == 1)
        #expect(single.proof(of: single.elements[3], byPoint: true).facts.count == 2)
        #expect(Self.list.proof(of: Self.list.elements[3]).facts.map(\.id.index) == [3, 2])
    }

    /// Found by the gate: every drop on a folder in Finder's list view was called off.
    @Test func aTriangleThatTurnsIntoAGroupIsTheSameRow() {
        func e(_ i: Int, _ role: String, _ label: String, y: Double) -> UIElement { UIElement(id: ElementID(generation: 1, index: i), role: role, label: label, frame: Rect(x: Double(i % 3) * 60, y: y, width: 50, height: 18)) }
        let s = Snapshot(generation: 1, app: AppInfo(bundleID: "a", name: "A"), elements: [
            e(0, "DisclosureTriangle", "", y: 0), e(1, "TextField", "", y: 0), e(2, "StaticText", "Folder", y: 0), e(4, "TextField", "", y: 40)])
        let proof = s.proof(of: s.elements[1])
        func failure(_ role: String, _ label: String = "", text: String = "Folder") -> Proof.Failure? {
            proof.failure { id in
                var look = Look(s.elements[id.index])
                if id.index == 0 { (look.role, look.label) = (role, label) }
                if id.index == 2 { look.label = text }
                return look
            }
        }
        #expect(proof.facts.count == 3 && failure("DisclosureTriangle") == nil && failure("Group") == nil)
        #expect(failure("Button") == .otherRow && failure("Group", "Delete") == .otherRow && failure("Group", text: "Other") == .otherRow)
    }

    @Test func aClockBesideItMayRunOn() {
        let s = Self.screen(["3 minutes ago", "3 minutes ago"]), proof = s.proof(of: s.elements[1])
        func look(_ text: String) -> (ElementID) -> Look? { { id in var l = Look(s.elements[id.index]); if id.index == 0 { l.label = text }; return l } }
        #expect(proof.failure(looking: look("4 minutes ago")) == nil)
        #expect(proof.failure(looking: look("40 minutes ago")) == .otherRow)
    }

    /// The runner asks the same proof of a newer snapshot, where nothing has the same handle.
    @Test func theRunnerAndTheDriversAgree() {
        for (now, follows) in [(Self.screen(["Ben", "Cy", "Dee"]), 1), (Self.screen(["Ann", "Eve", "Cy"]), nil), (Self.screen(["Ann", "Ben", "Cy"], shiftedBy: 7), 3)] as [(Snapshot, Int?)] {
            let found = now.rebind(Target.element(Self.list.elements[3].id), from: Self.list)
            #expect(found == follows.map { .element(now.elements[$0].id) })
        }
        // A bare point also notices something new beside it.
        let spot = Target.point(Point(x: 110, y: 10)), alone = UIElement(id: ElementID(generation: 1, index: 0), role: "Button", label: "OK", frame: Rect(x: 100, y: 0, width: 40, height: 20))
        var before = Self.list, after = Self.list
        before.elements = [alone]
        #expect(before.rebind(spot, from: before) == spot)
        after.elements = [alone, UIElement(id: ElementID(generation: 1, index: 1), role: "StaticText", label: "Pay $400", frame: Rect(x: 0, y: 0, width: 80, height: 20))]
        #expect(after.rebind(spot, from: before) == nil)
    }
}
