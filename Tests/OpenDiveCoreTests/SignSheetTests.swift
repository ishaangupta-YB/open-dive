import Foundation
@testable import OpenDiveCore
import OpenDiveTestKit
import Testing

@Suite struct SignSheetTests {
    private static let view = Viewport(screen: Rect(x: 100, y: 0, width: 1000, height: 500), image: Size(width: 500, height: 250))!
    private static func screen(_ elements: [(role: String, label: String, frame: Rect<ScreenSpace>?, subrole: String)]) -> Snapshot {
        Snapshot(generation: 1, app: AppInfo(bundleID: "a", name: "A"), elements: elements.enumerated().map { i, e in
            UIElement(id: ElementID(generation: 1, index: i), role: e.role, subrole: e.subrole, label: e.label, frame: e.frame)
        }, screenshot: Screenshot(data: Data(), mimeType: "image/jpeg", viewport: view))
    }
    private static func at(_ x: Double, _ y: Double, _ side: Double = 20) -> Rect<ScreenSpace> { Rect(x: x, y: y, width: side, height: side) }

    @Test func onlySmallControlsWithoutANameGetOnIt() throws {
        let s = Self.screen([("Button", "", Self.at(200, 100), ""), ("Button", "Save", Self.at(230, 100), ""), ("CheckBox", "", Self.at(260, 100, 14), ""), ("Button", "", Self.at(110, 10), "CloseButton"),
                             ("Button", " ", Self.at(290, 100), ""), ("Button", "", Self.at(300, 200, 200), ""), ("Button", "", nil, ""), ("Link", "", Self.at(1090, 100), ""), ("CheckBox", "", Self.at(330, 100, 20), ""), ("CheckBox", "", Self.at(360, 100, 38), "Switch")])
        let plan = try #require(SignSheet.layout(of: s))
        #expect(plan.cells.map(\.number) == [0, 4, 8], "the link is half outside the picture")
        // One point more on each side, in pixels of the picture; three pixels of the sheet for a point.
        #expect(plan.cells[0].source == Rect(x: 49.5, y: 49.5, width: 11, height: 11) && plan.cells[0].width == 60)
        #expect(SignSheet.layout(of: Self.screen([("Button", "Save", Self.at(230, 100), "")])) == nil)
        var blind = s
        blind.screenshot = nil
        #expect(SignSheet.layout(of: blind) == nil)
    }

    @Test func nothingOverlapsAndEverythingIsInside() throws {
        let many = (0..<200).map { (i: Int) -> (role: String, label: String, frame: Rect<ScreenSpace>?, subrole: String) in
            let x = 110 + Double(i % 40) * 24, y = 20 + Double(i / 40) * 60, side = Double(8 + i % 5 * 14)
            return ("Button", "", Rect(x: x, y: y, width: side, height: side), "")
        }
        let plan = try #require(SignSheet.layout(of: Self.screen(many)))
        #expect(plan.cells.count == 60)
        let places = plan.cells.map(\.frame)
        for c in plan.cells { #expect(c.frame.contains(Rect(x: c.x, y: c.y, width: c.width, height: c.height + SignSheet.labelHeight)), "the number has its place below the sign") }
        for (i, a) in places.enumerated() {
            #expect(a.minX >= 0 && a.minY >= 0 && a.maxX <= plan.width && a.maxY <= plan.height)
            for b in places[..<i] { #expect(a.intersection(b) == nil) }
        }
        #expect(plan.width <= 1200)
    }

    /// The number on the sheet is the one in the list, which follows an element from screen to screen.
    @Test func theSheetHasTheNumbersOfTheList() async {
        let desk = FakeDesktop(items: [.init("StaticText", "Title", frame: Self.at(200, 50)), .init("Button", "", frame: Self.at(200, 100)), .init("Button", "Go", frame: Self.at(240, 100))])
        await desk.configure {
            $0.drawsSigns = true
            $0.screenshot = Screenshot(data: Data(), mimeType: "image/jpeg", viewport: Self.view)
        }
        await desk.when(click: "Go") { $0.items.insert(.init("StaticText", "New", frame: Self.at(200, 20)), at: 0) }
        let model = ScriptedModel([{ history in
            guard case .observation(let s)? = history.last, let go = s.elements.first(where: { $0.label == "Go" }) else { return [] }
            return [.action(.click(.element(go.id)))]
        }, { _ in [.finished(summary: "Done.")] }])
        let runner = ContractTests.runner(desk, model, policy: ContractTests.Anything())
        _ = await runner.run("go")
        let shown = await runner.transcript.compactMap { if case .observation(let s) = $0 { s } else { nil } }, asked = await desk.signNumbers
        #expect(shown.count == 2 && shown.allSatisfy { $0.signs != nil })
        for (s, numbers) in zip(shown, asked) { #expect(numbers == [s.number(of: s.elements.first { $0.role == "Button" && $0.label.isEmpty }!)]) }
        #expect(asked.first == asked.last, "it kept its number although its index changed")
    }
}
