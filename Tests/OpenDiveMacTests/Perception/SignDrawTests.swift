import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import ScreenCaptureKit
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

/// The sheet enlarges three times whatever lies under a control without a name. So what is covered in the picture has to be covered on it.
extension Live { @Suite struct SignSecretTests {
    /// Signs side by side over all of an area and a little beyond, as if somebody had put buttons without a name there.
    private func signs(over area: Rect<ScreenSpace>, in s: Snapshot) -> Snapshot {
        var s = s
        s.elements = []
        let left = area.minX - 20, top = area.minY - 20
        for row in 0..<Int((area.size.height + 40) / 40) {
            for column in 0..<Int((area.size.width + 40) / 40) where s.elements.count < 60 {
                let frame = Rect<ScreenSpace>(x: left + Double(column) * 40, y: top + Double(row) * 40, width: 40, height: 40)
                s.elements.append(UIElement(id: ElementID(generation: s.generation, index: s.elements.count), role: "Button", frame: frame))
            }
        }
        return s
    }

    private func leak(on sheet: SignSheet?) throws -> CGRect? {
        let sheet = try #require(sheet, "no sheet, so this proves nothing")
        return Pixels(try #require(NSBitmapImageRep(data: sheet.data)?.cgImage)).leak(aboveDock: false)
    }

    /// The same signs cut from a picture in which nothing is covered. Without the colour there the test would be blind.
    private func expectItWouldShow(_ s: Snapshot, _ what: String) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let display = try #require(content.displays.first { $0.displayID == CGMainDisplayID() }), config = SCStreamConfiguration()
        (config.width, config.height, config.showsCursor) = (display.width, display.height, false)
        let open = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(display: display, excludingWindows: []), configuration: config)
        let size = Size(width: Double(open.width), height: Double(open.height))
        let view = try #require(Viewport(screen: Rect(x: display.frame.minX, y: display.frame.minY, width: display.frame.width, height: display.frame.height), image: size))
        #expect(try leak(on: SignSheet.draw(s, from: (open, view))) != nil, "\(what): not even an open picture shows it, so this proves nothing")
    }

    @Test(arguments: [false, true]) func aSignBesideAPasswordFieldShowsNothingOfIt(isSharp: Bool) async throws {
        let fixture = FixtureApp(), perception = Perception(excluded: [], isSharp: isSharp)
        defer { fixture.stop() }
        try await fixture.start("secure", [canary], in: MacDesktop())
        #expect(try await leakIsOnScreen())
        for look in 0..<4 {
            let s = try await perception.pictured()
            let field = try #require(s.elements.first(where: \.isSecure)?.frame), over = signs(over: field, in: s)
            if look == 0 { try await expectItWouldShow(over, "password field") }
            let found = try leak(on: await perception.signs(in: over))
            #expect(found == nil, "look \(look), full size \(isSharp): the field shows on the sheet at \(found!)")
        }
    }

    /// Once as it is, and once as if macOS had not left the window out, so that only our own cover protects it.
    @Test(arguments: [false, true], [true, false]) func aSignUnderAPrivateWindowShowsNothingOfIt(isSharp: Bool, macOSHelps: Bool) async throws {
        try await Task.sleep(for: .seconds(1.5)) // the round before had Calculator too
        let front = try await openApp("/System/Applications/Calculator.app"), secret = FixtureApp()
        defer { front.forceTerminate(); secret.stop() }
        let capture = ScreenCapture { try await ScreenStream.start($0, leavesOut: macOSHelps) }
        let perception = Perception(excluded: [""], capture: capture, isSharp: isSharp) // the test app has no bundle, so its ID is empty
        try await secret.start("patch", ["120", "140", "300", "160", "framed"], in: MacDesktop())
        front.activate()
        #expect(try await leakIsOnScreen())
        for look in 0..<4 {
            let s = try await eventually("a picture with Calculator in front", within: .seconds(20)) {
                let s = try await perception.observe(.full())
                return s.screenshot != nil && s.app.processID == front.processIdentifier ? s : nil
            }
            let over = signs(over: Rect(x: 120, y: 140, width: 300, height: 160), in: s)
            if look == 0 { try await expectItWouldShow(over, "private window") }
            let found = try leak(on: await perception.signs(in: over))
            #expect(found == nil, "look \(look), full size \(isSharp), macOS helps \(macOSHelps): the window shows on the sheet at \(found!)")
        }
    }
} }
