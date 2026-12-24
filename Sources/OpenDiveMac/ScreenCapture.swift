import CoreGraphics
import Foundation
import ImageIO
import OpenDiveCore
import ScreenCaptureKit

/// Takes the screenshots the model sees. Phase 1 replaces the one-shot call with a persistent stream.
struct ScreenCapture: Sendable {
    /// Bundle IDs that must never appear in a screenshot. Our own windows are always left out.
    var excluded: Set<String>
    var maxLongEdge = 1568.0
    var maxPixels = 1_150_000.0

    /// `masks` are secure fields, painted over before the image is encoded.
    func capture(around focus: Rect<ScreenSpace>?, masks: [Rect<ScreenSpace>]) async throws -> Screenshot {
        let content: SCShareableContent
        do { content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) }
        catch { throw DriverError.permissionLost("Screen Recording") }
        let center = focus.map { CGPoint(x: $0.center.x, y: $0.center.y) }
        guard let display = content.displays.first(where: { d in center.map(d.frame.contains) ?? false }) ?? content.displays.first else {
            throw DriverError.unsupported("no display")
        }
        let hidden = content.applications.filter { excluded.contains($0.bundleIdentifier) || $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: hidden, exceptingWindows: [])
        let pixels = Size(width: display.frame.width * Double(filter.pointPixelScale), height: display.frame.height * Double(filter.pointPixelScale))
        let fitted = Viewport.fittedImageSize(for: pixels, maxLongEdge: maxLongEdge, maxPixels: maxPixels)
        let config = SCStreamConfiguration()
        config.width = Int(fitted.width)
        config.height = Int(fitted.height)
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

        let area = Rect<ScreenSpace>(x: display.frame.minX, y: display.frame.minY, width: display.frame.width, height: display.frame.height)
        guard let viewport = Viewport(screen: area, image: Size(width: Double(image.width), height: Double(image.height))) else {
            throw DriverError.unsupported("empty display")
        }
        return Screenshot(data: try Self.encode(image, masks: masks, viewport: viewport), mimeType: "image/jpeg", viewport: viewport)
    }

    static func encode(_ image: CGImage, masks: [Rect<ScreenSpace>], viewport: Viewport) throws -> Data {
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw DriverError.unsupported("image encoding")
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        for mask in masks {
            guard let visible = mask.intersection(viewport.screen) else { continue }
            let a = viewport.toImage(visible.origin), b = viewport.toImage(Point(x: visible.maxX, y: visible.maxY))
            // Core Graphics counts from the bottom; one extra pixel covers antialiased edges.
            context.fill(CGRect(x: a.x - 1, y: Double(image.height) - b.y - 1, width: b.x - a.x + 2, height: b.y - a.y + 2))
        }
        let data = NSMutableData()
        guard let masked = context.makeImage(),
              let out = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { throw DriverError.unsupported("image encoding") }
        CGImageDestinationAddImage(out, masked, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(out) else { throw DriverError.unsupported("image encoding") }
        return data as Data
    }
}
