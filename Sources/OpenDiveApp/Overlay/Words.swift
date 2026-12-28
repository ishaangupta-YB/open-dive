import AppKit
import OpenDiveCore

/// The agent's words on the overlay. All of them carry its arrow, and whole sentences its name as well: they come from a
/// model, and must not be taken for something we ask. They are plain text, never a button or a link.
@MainActor enum Words {
    private static let widest = 280.0, caption = 17.0, disc = 24.0
    private struct Look { var font: NSFont, x: Double, y: Double, sign: Double, hasCaption = false, hasDisc = false }

    private static func look(_ style: OverlayLayout.Style) -> Look {
        switch style {
        case .reply, .bubble: Look(font: .systemFont(ofSize: 14), x: 13, y: 10, sign: 0, hasCaption: true)
        case .label: Look(font: .systemFont(ofSize: 12, weight: .medium), x: 10, y: 5, sign: 15)
        case .badge: Look(font: .monospacedDigitSystemFont(ofSize: 17, weight: .semibold), x: 12, y: 6, sign: 17)
        case .step: Look(font: .systemFont(ofSize: 12, weight: .medium), x: 4, y: 4, sign: 0, hasDisc: true)
        }
    }

    static func size(_ text: String, _ style: OverlayLayout.Style, _ number: Int?) -> Size {
        let look = look(style), words = extent(text, look)
        if look.hasDisc {
            guard !text.isEmpty else { return Size(width: disc + 2 * look.x, height: disc + 2 * look.y) }
            return Size(width: look.x + disc + 7 + words.width + 11, height: max(disc, words.height) + 2 * look.y)
        }
        let least = look.hasCaption ? name.size().width + 15 : 0
        return Size(width: max(words.width, least) + look.sign + 2 * look.x, height: words.height + 2 * look.y + (look.hasCaption ? caption : 0))
    }

    /// Everything inside a box of that size, measured from its upper left corner.
    static func layers(_ text: String, _ style: OverlayLayout.Style, _ number: Int?, _ paint: Paint, sign color: Paint.RGB? = nil, in box: CGSize, scale: Double) -> [CALayer] {
        let look = look(style), words = extent(text, look), ink = NSColor(paint.ink)
        var out: [CALayer] = [], x = look.x, y = look.y
        if look.hasDisc {
            let place = CGRect(x: x, y: (box.height - disc) / 2, width: disc, height: disc), n = NSAttributedString(string: "\(number ?? 0)", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold), .foregroundColor: NSColor(paint.fill)])
            out.append(shape(CGPath(ellipseIn: place, transform: nil), fill: ink))
            let size = n.size()
            out.append(line(n, CGRect(x: place.midX - size.width / 2 - 1, y: place.midY - size.height / 2, width: size.width + 2, height: size.height), scale))
            x += disc + 7
            y = (box.height - words.height) / 2
        } else if look.hasCaption {
            out.append(sign(CGPoint(x: x + 5, y: y + 6.5), 11, NSColor(color ?? paint.ink)))
            let name = NSMutableAttributedString(attributedString: name)
            name.addAttribute(.foregroundColor, value: ink, range: NSRange(location: 0, length: name.length))
            out.append(line(name, CGRect(x: x + 15, y: y - 0.5, width: name.size().width + 2, height: 14), scale))
            y += caption
        } else {
            out.append(sign(CGPoint(x: x + look.sign / 2 - 2.5, y: box.height / 2), look.sign * 0.75, NSColor(color ?? paint.ink)))
            x += look.sign
        }
        if !text.isEmpty { out.append(line(string(text, look, ink), CGRect(x: x, y: y, width: words.width, height: words.height), scale)) }
        return out
    }

    private static let name = NSAttributedString(string: Brand.name, attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .semibold)])

    private static func string(_ text: String, _ look: Look, _ ink: NSColor = .black) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: look.font, .foregroundColor: ink])
    }

    private static func extent(_ text: String, _ look: Look) -> CGSize {
        guard !text.isEmpty else { return .zero }
        // The same typesetter that the layer uses, or a word could wrap where nobody left room for it.
        let setter = CTFramesetterCreateWithAttributedString(string(text, look))
        let size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil, CGSize(width: widest, height: 2_000), nil)
        return CGSize(width: size.width.rounded(.up) + 1, height: size.height.rounded(.up) + 1)
    }

    private static func line(_ text: NSAttributedString, _ frame: CGRect, _ scale: Double) -> CATextLayer {
        let layer = CATextLayer()
        layer.string = text
        layer.isWrapped = true
        layer.contentsScale = scale
        layer.frame = frame
        return layer
    }

    private static func sign(_ center: CGPoint, _ size: Double, _ ink: NSColor) -> CALayer {
        let layer = shape(LogoShape.path(Logo.glyph, size), fill: ink)
        layer.position = CGPoint(x: center.x - size / 2, y: center.y - size / 2)
        return layer
    }

    static func shape(_ path: CGPath, fill: NSColor? = nil, stroke: NSColor? = nil, width: Double = 0) -> CAShapeLayer {
        let layer = CAShapeLayer()
        layer.path = path
        layer.fillColor = fill?.cgColor
        layer.strokeColor = stroke?.cgColor
        layer.lineWidth = width
        layer.lineCap = .round
        layer.lineJoin = .round
        return layer
    }
}

extension NSColor {
    convenience init(_ c: Paint.RGB, alpha: Double = 1) { self.init(srgbRed: c.r, green: c.g, blue: c.b, alpha: alpha) }
}
