import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import Testing

@Suite struct SignDrawTests {
    /// Two signs in a picture half as large as the screen: the right piece, the right way up, beside its number.
    @Test func everySignStandsBesideItsNumber() throws {
        let view = try #require(Viewport(screen: Rect(x: 0, y: 0, width: 800, height: 400), image: Size(width: 400, height: 200)))
        let bitmap = try #require(CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        bitmap.setFillColor(.white)
        bitmap.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        /// In points of the screen, from the top.
        func paint(_ r: CGRect, _ color: CGColor) { bitmap.setFillColor(color); bitmap.fill(CGRect(x: r.minX / 2, y: 200 - r.maxY / 2, width: r.width / 2, height: r.height / 2)) }
        paint(CGRect(x: 100, y: 40, width: 40, height: 20), CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)) // upper half magenta
        paint(CGRect(x: 100, y: 60, width: 40, height: 20), CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1)) // lower half blue
        paint(CGRect(x: 600, y: 300, width: 40, height: 40), CGColor(srgbRed: 0, green: 0.6, blue: 0, alpha: 1))
        let whole = try #require(bitmap.makeImage())
        let jpeg = try #require(NSBitmapImageRep(cgImage: whole).representation(using: .jpeg, properties: [.compressionFactor: 1]))
        let elements = [CGRect(x: 100, y: 40, width: 40, height: 40), CGRect(x: 600, y: 300, width: 40, height: 40)].enumerated().map { i, r in
            UIElement(id: ElementID(generation: 1, index: i), role: "Button", frame: Rect(x: r.minX, y: r.minY, width: r.width, height: r.height))
        }
        let snapshot = Snapshot(generation: 1, app: AppInfo(bundleID: "a", name: "A"), elements: elements, screenshot: Screenshot(data: jpeg, mimeType: "image/jpeg", viewport: view))
        let start = ContinuousClock.now
        let sheet = try #require(SignSheet.draw(snapshot))
        let took = (ContinuousClock.now - start) / .milliseconds(1)
        let plan = try #require(SignSheet.layout(of: snapshot))
        let drawn = try #require(NSBitmapImageRep(data: sheet.data)?.cgImage)
        let shown = Pixels(drawn)
        print("METRIC sign_sheet_ms \(took) bytes=\(sheet.data.count)")
        #expect(Double(shown.width) == plan.width && Double(shown.height) == plan.height)
        func color(_ i: Int, _ down: Double) -> (r: Int, g: Int, b: Int) { let c = plan.cells[i]; return shown.color(Int(c.x + c.width / 2), Int(c.y + c.height * down)) }
        let top = color(0, 0.25), bottom = color(0, 0.75), other = color(1, 0.5)
        #expect(top.r > 200 && top.b > 200 && top.g < 80, "\(top)")
        #expect(bottom.r < 80 && bottom.b > 200, "\(bottom)")
        #expect(other.g > 100 && other.r < 80 && other.b < 80, "\(other)")
        for c in plan.cells {
            var red = 0
            for x in Int(c.frame.minX) + 3..<Int(c.frame.maxX) - 3 {
                for y in Int(c.y + c.height) + 2..<Int(c.frame.maxY) - 2 {
                    let p = shown.color(x, y)
                    if p.r > p.g + 60, p.r > p.b + 60 { red += 1 }
                }
            }
            #expect(red > 20, "no number below \(c.number)")
        }
    }
}
