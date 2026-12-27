import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import OpenDiveCore

/// A private copy of a frame, in which secrets are painted over before anything leaves this process.
struct Picture {
    let viewport: Viewport
    private let context: CGContext
    /// In points, and rather too round than not enough: windows with a toolbar have about 26.
    private static let corner = 32.0

    init?(_ frame: Frame) {
        viewport = frame.viewport
        let pixels = frame.pixels, width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue), let target = context.data,
              CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let source = CVPixelBufferGetBaseAddress(pixels) else { return nil }
        for y in 0..<height { memcpy(target + y * width * 4, source + y * CVPixelBufferGetBytesPerRow(pixels), width * 4) }
        // From here on, count from the top like everything else in this project.
        context.translateBy(x: 0, y: Double(height))
        context.scaleBy(x: 1, y: -1)
        self.context = context
    }

    /// Paints over an area, except where `front` windows hide it anyway. One pixel more on every side
    /// covers blurred edges. A window has round corners, and what is behind shows through beside them.
    func cover(_ area: Rect<ScreenSpace>, behind front: [Rect<ScreenSpace>] = [], gray: Double = 0) {
        context.saveGState()
        defer { context.restoreGState() }
        for window in front {
            context.addRect(CGRect(x: 0, y: 0, width: context.width, height: context.height))
            let area = viewport.toImage(window), round = Self.corner * area.width / max(window.size.width, 1)
            context.addPath(CGPath(roundedRect: area, cornerWidth: min(round, area.width / 2), cornerHeight: min(round, area.height / 2), transform: nil))
            context.clip(using: .evenOdd)
        }
        context.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
        context.fill(viewport.toImage(area).insetBy(dx: -1, dy: -1))
    }

    /// True when an area is one flat colour, so text that is said to be there cannot be seen by anyone.
    func isFlat(_ area: Rect<ScreenSpace>) -> Bool {
        let r = viewport.toImage(area).intersection(CGRect(x: 0, y: 0, width: context.width, height: context.height)).integral
        guard r.width >= 4, r.height >= 4, let data = context.data else { return false }
        let columns = Int(min(r.width, 400)), first = data.load(fromByteOffset: Int(r.midY) * context.bytesPerRow + Int(r.minX) * 4, as: UInt32.self)
        func differs(_ pixel: UInt32) -> Bool { [0, 8, 16].contains { abs(Int(pixel >> $0 & 255) - Int(first >> $0 & 255)) > 6 } }
        // The middle first: that is where letters are, and one difference is enough.
        for step in [4, 5, 3, 6, 2, 7, 1] {
            let line = data + (Int(r.minY) + Int(r.height) * step / 8) * context.bytesPerRow + Int(r.minX) * 4
            for x in 0..<columns {
                let pixel = line.load(fromByteOffset: x * 4, as: UInt32.self)
                if pixel != first, differs(pixel) { return false }
            }
        }
        return true
    }

    /// Mean brightness of an area on a grid, row by row from the top left.
    func brightness(of area: Rect<ScreenSpace>, columns: Int, rows: Int) -> [UInt8]? {
        guard let image = context.makeImage()?.cropping(to: viewport.toImage(area)),
              let small = CGContext(data: nil, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns, space: CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo: CGImageAlphaInfo.none.rawValue), let data = small.data else { return nil }
        small.interpolationQuality = .high
        small.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
        return [UInt8](UnsafeRawBufferPointer(start: data, count: columns * rows))
    }

    /// All of it, with what is covered.
    func whole() -> CGImage? { context.makeImage() }

    /// `limits` makes it smaller, if it is larger than that.
    func screenshot(within limits: ImageLimits? = nil) -> Screenshot? {
        let data = NSMutableData()
        guard var image = context.makeImage() else { return nil }
        var viewport = viewport
        if let limits {
            let size = Viewport.fittedImageSize(for: viewport.image, maxLongEdge: limits.maxLongEdge, maxPixels: limits.maxPixels)
            if size.width < viewport.image.width {
                guard let smaller = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: context.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: context.bitmapInfo.rawValue), let new = Viewport(screen: viewport.screen, image: size) else { return nil }
                smaller.interpolationQuality = .high
                smaller.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
                guard let small = smaller.makeImage() else { return nil }
                (image, viewport) = (small, new)
            }
        }
        guard let out = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(out) else { return nil }
        return Screenshot(data: data as Data, mimeType: "image/jpeg", viewport: viewport)
    }
}
