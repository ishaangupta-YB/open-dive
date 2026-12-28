@testable import OpenDiveCore
import Testing

@Suite struct ScrollPlaceTests {
    private func e(_ i: Int, _ role: String, _ y: Double, _ height: Double) -> UIElement {
        UIElement(id: ElementID(generation: 1, index: i), role: role, frame: Rect(x: 20, y: y, width: 1200, height: height))
    }

    /// The middle of a long page lies below the screen. macOS then does not say what is there, and every scroll over the page was refused.
    @Test func aLongPageIsScrolledWhereItCanBeSeen() throws {
        let window = e(0, "Window", 30, 700), page = e(1, "WebArea", 110, 1656), scrolled = e(2, "WebArea", -900, 1656), field = e(3, "TextField", 300, 30), below = e(4, "Button", 5_000, 30)
        let s = Snapshot(generation: 1, app: AppInfo(bundleID: "a", name: "A"), elements: [window, page, scrolled, field, below])
        for long in [page, scrolled] {
            let place = try #require(s.scrollPlace(long))
            #expect(place.minY >= 30 && place.maxY <= 730 && window.frame!.contains(place.center), "\(place)")
        }
        #expect(s.scrollPlace(field) == field.frame)
        #expect(s.scrollPlace(below) == below.frame, "nothing of it can be seen, so nothing is made up")
    }
}
