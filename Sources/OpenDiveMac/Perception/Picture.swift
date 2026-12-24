import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import OpenDiveCore

/// A private copy of a frame, in which secrets are painted over before anything leaves this process.
struct Picture {
    let viewport: Viewport
    private let context: CGContext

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
    /// covers blurred edges.
    func cover(_ area: Rect<ScreenSpace>, behind front: [Rect<ScreenSpace>] = [], gray: Double = 0) {
        context.saveGState()
        defer { context.restoreGState() }
        for window in front {
            context.addRect(CGRect(x: 0, y: 0, width: context.width, height: context.height))
            context.addRect(viewport.toImage(window))
            context.clip(using: .evenOdd)
        }
        context.setFillColor(CGColor(gray: gray, alpha: 1))
        context.fill(viewport.toImage(area).insetBy(dx: -1, dy: -1))
    }

    /// True when an area is one flat colour, so text that is said to be there cannot be seen by anyone.
    func isFlat(_ area: Rect<ScreenSpace>) -> Bool {
        let r = viewport.toImage(area).intersection(CGRect(x: 0, y: 0, width: context.width, height: context.height)).integral
        guard r.width >= 4, r.height >= 4, let data = context.data else { return false }
        func channels(_ x: Int, _ y: Int) -> [Int] { (0..<3).map { Int(data.load(fromByteOffset: y * context.bytesPerRow + x * 4 + $0, as: UInt8.self)) } }
        let first = channels(Int(r.minX), Int(r.midY))
        for step in 1...7 {
            let y = Int(r.minY) + Int(r.height) * step / 8
            for x in Int(r.minX)..<Int(min(r.maxX, r.minX + 400)) where zip(channels(x, y), first).contains(where: { abs($0 - $1) > 6 }) { return false }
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

    func screenshot() -> Screenshot? {
        let data = NSMutableData()
        guard let image = context.makeImage(), let out = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(out) else { return nil }
        return Screenshot(data: data as Data, mimeType: "image/jpeg", viewport: viewport)
    }
}
