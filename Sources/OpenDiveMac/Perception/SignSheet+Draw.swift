import AppKit
import ImageIO
import OpenDiveCore

extension SignSheet {
    /// Costs a few milliseconds, and only on screens with controls that have no name.
    static func draw(_ snapshot: Snapshot, from larger: (image: CGImage, viewport: Viewport)? = nil) -> SignSheet? {
        guard let plan = layout(of: snapshot, from: larger?.viewport), let shot = snapshot.screenshot,
              let picture = larger?.image ?? CGImageSourceCreateWithData(shot.data as CFData, nil).flatMap({ CGImageSourceCreateImageAtIndex($0, 0, nil) }),
              let context = CGContext(data: nil, width: Int(plan.width), height: Int(plan.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: plan.width, height: plan.height))
        context.interpolationQuality = .high
        for cell in plan.cells {
            // Cropping counts from the top, drawing from the bottom.
            let from = CGRect(x: cell.source.minX, y: cell.source.minY, width: cell.source.size.width, height: cell.source.size.height).integral
            guard let part = picture.cropping(to: from) else { continue }
            context.draw(part, in: CGRect(x: cell.x, y: plan.height - cell.y - cell.height, width: cell.width, height: cell.height))
            let box = cell.frame
            context.setStrokeColor(CGColor(srgbRed: 0.45, green: 0.45, blue: 0.45, alpha: 1))
            context.stroke(CGRect(x: box.minX, y: plan.height - box.maxY, width: box.size.width, height: box.size.height), width: 2)
            let words = CTLineCreateWithAttributedString(NSAttributedString(string: "e\(cell.number)", attributes: [
                .font: CTFontCreateUIFontForLanguage(.emphasizedSystem, 19, nil)!, .foregroundColor: CGColor(srgbRed: 0.7, green: 0, blue: 0, alpha: 1),
            ]))
            context.textPosition = CGPoint(x: box.center.x - CTLineGetTypographicBounds(words, nil, nil, nil) / 2, y: plan.height - box.maxY + 9)
            CTLineDraw(words, context)
        }
        let data = NSMutableData()
        guard let image = context.makeImage(), let out = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(out) ? SignSheet(data: data as Data, mimeType: "image/jpeg", size: Size(width: plan.width, height: plan.height)) : nil
    }
}
