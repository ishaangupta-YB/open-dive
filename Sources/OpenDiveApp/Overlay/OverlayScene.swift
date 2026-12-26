import AppKit
import OpenDiveCore

/// The overlay's picture on one display, as layers in screen coordinates, where y goes down. Whatever moves is handed to Core Animation
/// once and then moves without us.
@MainActor final class OverlayScene {
    let root = CALayer()
    let cursor = AgentCursor()
    /// Everything but the cursor, moved so that screen coordinates fit.
    private let world = CALayer()
    private var drawn: [Mark.ID: Drawn] = [:]
    private var scale = 1.0, mode = Theme.Mode.light
    private struct Drawn { var layer: CALayer, item: OverlayLayout.Item, origin: CGPoint }

    /// How long a mark takes to where its target has gone. Shorter than the time between two looks.
    static let glide = 0.2

    init() {
        world.anchorPoint = .zero
        root.addSublayer(world)
        world.addSublayer(cursor.layer)
        cursor.layer.zPosition = 1
    }

    func place(_ display: Rect<ScreenSpace>, scale: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        world.position = CGPoint(x: -display.minX, y: -display.minY)
        CATransaction.commit()
        if scale != self.scale { // text is drawn for one resolution
            for old in drawn.values { old.layer.removeFromSuperlayer() }
            drawn = [:]
        }
        self.scale = scale
        cursor.layer.sharpen(scale)
    }

    func layer(of id: Mark.ID) -> CALayer? { drawn[id]?.layer }

    func show(_ layout: OverlayLayout, _ hand: SessionState.Cursor?, from home: CGPoint? = nil, pace: Preferences.Pace = .balanced, isWaiting: Bool, isStill: Bool, mode: Theme.Mode = .light) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if mode != self.mode { // a layer keeps the colour it was given
            for old in drawn.values { old.layer.removeFromSuperlayer() }
            (drawn, self.mode) = ([:], mode)
        }
        for (id, old) in drawn where !layout.items.contains(where: { $0.id == id }) {
            leave(old.layer)
            drawn[id] = nil
        }
        for item in layout.items {
            let corner = item.mark.frame?.origin ?? item.box?.origin ?? Point(x: 0, y: 0), origin = CGPoint(x: corner.x, y: corner.y), shape = item.relative(to: corner)
            let old = drawn[item.id]
            if let old, old.item == shape {
                guard old.origin != origin else { continue }
                glide(old.layer, to: origin, isStill)
                drawn[item.id]?.origin = origin
                continue
            }
            let new = picture(of: shape)
            new.sharpen(scale)
            new.position = origin
            if let old {
                // Words that grow or turn to another side must not blink, but may still be on their way.
                if old.origin != origin, !isStill { new.position = old.layer.presentation()?.position ?? old.origin; glide(new, to: origin, false) }
                world.replaceSublayer(old.layer, with: new)
            } else {
                world.addSublayer(new)
                enter(new, isStill)
            }
            drawn[item.id] = Drawn(layer: new, item: shape, origin: origin)
        }
        cursor.show(hand, from: home, pace: pace, isWaiting: isWaiting, isStill: isStill)
    }

    // MARK: Movement

    private func glide(_ layer: CALayer, to place: CGPoint, _ isStill: Bool) {
        let from = layer.presentation()?.position ?? layer.position
        layer.position = place
        guard !isStill else { return layer.removeAnimation(forKey: "glide") }
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = from
        move.duration = Self.glide
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(move, forKey: "glide")
    }

    private func enter(_ layer: CALayer, _ isStill: Bool) {
        layer.add(.fade(from: 0, to: 1, 0.18), forKey: "enter")
        guard !isStill else { return }
        for stroke in layer.sublayers ?? [] where stroke.name == "stroke" {
            let draw = CABasicAnimation(keyPath: "strokeEnd")
            draw.fromValue = 0
            draw.duration = 0.35
            draw.timingFunction = CAMediaTimingFunction(name: .easeOut)
            stroke.add(draw, forKey: "draw")
        }
    }

    private func leave(_ layer: CALayer) {
        layer.opacity = 0
        CATransaction.begin()
        CATransaction.setCompletionBlock { layer.removeFromSuperlayer() }
        layer.add(.fade(from: layer.presentation()?.opacity ?? 1, to: 0, 0.15), forKey: "leave")
        CATransaction.commit()
    }

    // MARK: Pictures

    private func picture(of item: OverlayLayout.Item) -> CALayer {
        let isSentence = item.style == .bubble || item.style == .reply, chosen = item.mark.color?.paint
        let layer = CALayer(), paint = chosen ?? .ours(mode, isSentence: isSentence), fill = NSColor(paint.fill), ink = NSColor(paint.ink)
        layer.anchorPoint = .zero
        func stroke(_ path: CGPath, _ width: Double) {
            for (color, w) in [(ink, width + 3), (fill, width)] {
                let line = Words.shape(path, stroke: color, width: w)
                line.name = "stroke"
                layer.addSublayer(line)
            }
        }
        if let r = item.outline.map(CGRect.init(_:)) {
            switch item.mark.shape {
            // An ellipse around something wide would run through what is above and below it.
            case .circle: let round = min(r.width, r.height) / 2; stroke(r.width < r.height * 1.6 && r.height < r.width * 1.6 ? CGPath(ellipseIn: r.insetBy(dx: -r.width * 0.08, dy: -r.height * 0.08), transform: nil) : CGPath(roundedRect: r, cornerWidth: round, cornerHeight: round, transform: nil), 3.5)
            case .box: stroke(CGPath(roundedRect: r, cornerWidth: min(7, r.width / 2), cornerHeight: min(7, r.height / 2), transform: nil), 3.5)
            case .step: stroke(CGPath(roundedRect: r, cornerWidth: min(7, r.width / 2), cornerHeight: min(7, r.height / 2), transform: nil), 2)
            case .underline: stroke(.line([CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.maxX, y: r.midY)]), 4)
            case .line: stroke(.curve(through: item.mark.points.map { CGPoint(x: $0.x, y: $0.y) }), 4)
            case .arrow, .bubble, .badge: break
            }
        }
        if let link = item.link, item.mark.shape == .arrow { stroke(.arrow(from: CGPoint(link.from), to: CGPoint(link.to)), 4.5) }
        guard item.hasWords, let box = item.box.map(CGRect.init(_:)) else { return layer }

        // A step has a round number in it, and its ground follows that.
        let radius = item.style == .step ? box.height / 2 > 16 ? Theme.Radius.extraLarge : box.height / 2 : isSentence ? Theme.Radius.extraLarge : Theme.Radius.medium
        var ground = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
        if let link = item.link, item.mark.shape != .arrow { ground = ground.union(.tail(from: CGPoint(link.from), to: CGPoint(link.to), into: box)) }
        let back = Words.shape(ground, fill: fill, stroke: chosen == nil ? NSColor(Theme.color(.border, mode)) : ink.withAlphaComponent(0.85), width: chosen == nil ? 1 : 1.5)
        back.shadowPath = ground
        back.shadowOpacity = 0.18
        back.shadowRadius = 7
        back.shadowOffset = CGSize(width: 0, height: 2)
        layer.addSublayer(back)
        for words in Words.layers(item.mark.text, item.style, item.mark.number, paint, sign: chosen == nil && isSentence ? Paint.agent.fill : paint.ink, in: box.size, scale: scale) {
            words.position.x += box.minX
            words.position.y += box.minY
            layer.addSublayer(words)
        }
        return layer
    }
}

extension OverlayLayout.Item {
    /// The same item measured from `p`, so that one that only moved is recognised.
    fileprivate func relative(to p: Point<ScreenSpace>) -> Self {
        func near(_ v: Double) -> Double { (v * 4).rounded() / 4 }
        func point(_ q: Point<ScreenSpace>) -> Point<ScreenSpace> { Point(x: near(q.x - p.x), y: near(q.y - p.y)) }
        func rect(_ r: Rect<ScreenSpace>) -> Rect<ScreenSpace> { Rect(x: near(r.minX - p.x), y: near(r.minY - p.y), width: near(r.size.width), height: near(r.size.height)) }
        var out = self
        out.mark.frame = mark.frame.map(rect)
        out.mark.points = mark.points.map(point)
        out.outline = outline.map(rect)
        out.box = box.map(rect)
        if let link { out.link?.from = point(link.from); out.link?.to = point(link.to) }
        return out
    }
}

extension CGRect { init(_ r: Rect<ScreenSpace>) { self.init(x: r.minX, y: r.minY, width: r.size.width, height: r.size.height) } }
extension CGPoint { init(_ p: Point<ScreenSpace>) { self.init(x: p.x, y: p.y) } }

extension CALayer {
    /// Layers of our own know nothing of the display they are on, and would be drawn for one without Retina.
    fileprivate func sharpen(_ scale: Double) {
        contentsScale = scale
        for part in (sublayers ?? []) + [mask].compactMap({ $0 }) { part.sharpen(scale) }
    }
}

extension CAAnimation {
    static func fade(from: Float, to: Float, _ duration: Double) -> CAAnimation {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = to
        fade.duration = duration
        return fade
    }
}

extension CGPath {
    static func line(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        return path
    }

    /// Through the middles of the pieces, which rounds the corners of a few points into a drawn line.
    static func curve(through p: [CGPoint]) -> CGPath {
        guard p.count > 2 else { return line(p) }
        let path = CGMutablePath()
        path.move(to: p[0])
        for i in 1..<(p.count - 1) {
            let end = i == p.count - 2 ? p[i + 1] : CGPoint(x: (p[i].x + p[i + 1].x) / 2, y: (p[i].y + p[i + 1].y) / 2)
            path.addQuadCurve(to: end, control: p[i])
        }
        return path
    }

    static func arrow(from a: CGPoint, to b: CGPoint) -> CGPath {
        let path = CGMutablePath(), dx = b.x - a.x, dy = b.y - a.y, length = max(hypot(dx, dy), 1)
        // A slight bend, so that it looks drawn and is not mistaken for part of the window.
        let bend = CGPoint(x: (a.x + b.x) / 2 - dy * 0.14, y: (a.y + b.y) / 2 + dx * 0.14)
        path.move(to: a)
        path.addQuadCurve(to: b, control: bend)
        let angle = atan2(b.y - bend.y, b.x - bend.x), head = min(15, length * 0.45)
        path.move(to: CGPoint(x: b.x - head * cos(angle - 0.55), y: b.y - head * sin(angle - 0.55)))
        path.addLine(to: b)
        path.addLine(to: CGPoint(x: b.x - head * cos(angle + 0.55), y: b.y - head * sin(angle + 0.55)))
        return path
    }

    /// The point of a speech bubble. Starts inside the box, so that no seam shows.
    static func tail(from a: CGPoint, to b: CGPoint, into box: CGRect) -> CGPath {
        let length = max(hypot(b.x - a.x, b.y - a.y), 1), half = min(8, min(box.width, box.height) / 3)
        let u = CGPoint(x: (b.x - a.x) / length, y: (b.y - a.y) / length), base = CGPoint(x: a.x - u.x * 6, y: a.y - u.y * 6), path = CGMutablePath()
        path.addLines(between: [CGPoint(x: base.x - u.y * half, y: base.y + u.x * half), b, CGPoint(x: base.x + u.y * half, y: base.y - u.x * half)])
        path.closeSubpath()
        return path
    }
}
