import AppKit
import OpenDiveCore

/// The agent's own pointer: an arrow in our colour, a little larger than the system's, so that nobody takes one for the
/// other. It sets off from the person's pointer, glides to each place, and shows there what is done. Core Animation
/// moves it, so our process rests while it travels.
@MainActor final class AgentCursor {
    /// Its position is the tip.
    let layer = CALayer()
    let arrow: CALayer, halo: CALayer
    private let ripples: [CALayer], tag = CALayer(), signs: [SessionState.Cursor.Gesture: CALayer]
    private var last: SessionState.Cursor?, way: (glide: Glide, since: Double)?

    init() {
        (arrow, halo) = (Pointer.arrow(), Self.glow())
        ripples = [2.5, 1.5].map { Words.shape(CGPath(ellipseIn: CGRect(x: -9, y: -9, width: 18, height: 18), transform: nil), stroke: NSColor(Paint.agent.fill), width: $0) }
        signs = [.type: Self.dots(), .scroll: Self.chevrons(), .drag: Self.grip()]
        let pill = Words.shape(CGPath(roundedRect: Self.pill, cornerWidth: Self.pill.height / 2, cornerHeight: Self.pill.height / 2, transform: nil), fill: NSColor(Paint.agent.fill), stroke: .white, width: 1.5)
        Pointer.cast(pill)
        tag.addSublayer(pill)
        for sign in signs.values { sign.opacity = 0; tag.addSublayer(sign) }
        for part in [halo] + ripples + [arrow, tag] { layer.addSublayer(part) }
        for part in ripples + [tag, layer] { part.opacity = 0 }
    }

    /// - Parameter home: where the person's pointer is, from which the first way begins.
    func show(_ new: SessionState.Cursor?, from home: CGPoint? = nil, pace: Preferences.Pace = .balanced, isWaiting: Bool, isStill: Bool) {
        let old = last, opacity: Float = new == nil ? 0 : isWaiting ? 0.45 : 1
        last = new
        if layer.opacity != opacity {
            layer.add(.fade(from: layer.presentation()?.opacity ?? layer.opacity, to: opacity, 0.2), forKey: "fade")
            layer.opacity = opacity
        }
        breathe(new != nil && !isWaiting && !isStill)
        guard let new else { way = nil; return hold(nil) }
        guard new != old else { return }
        let arrival = go(to: new.at, from: old == nil ? home : nil, isFirst: old == nil, pace, isStill)
        play(new.gesture, after: arrival, isStill)
    }

    /// While something is dragged the arrow holds it, and goes where the system's pointer goes.
    func carry(to place: Point<ScreenSpace>) {
        guard last?.gesture == .drag else { return }
        layer.removeAnimation(forKey: "go")
        layer.position = CGPoint(place)
        way = (Glide(from: place, to: place), CACurrentMediaTime())
    }

    /// Seconds until it is there.
    private func go(to place: Point<ScreenSpace>, from home: CGPoint?, isFirst: Bool, _ pace: Preferences.Pace, _ isStill: Bool) -> Double {
        let now = CACurrentMediaTime()
        // Asked of the way itself and not of the screen, which is a frame behind.
        let t = way.map { $0.glide.duration > 0 ? (now - $0.since) / $0.glide.duration : 1 } ?? 1
        let here = way.map { $0.glide.place(at: t) } ?? Point(x: layer.position.x, y: layer.position.y), speed = way?.glide.velocity(at: t) ?? Point(x: 0, y: 0)
        let from = isFirst ? home.map { Point<ScreenSpace>(x: $0.x, y: $0.y) } ?? place : here
        let glide = Glide(from: isStill ? place : from, to: place, velocity: isFirst ? Point(x: 0, y: 0) : speed, pace: pace)
        way = (glide, now)
        layer.position = CGPoint(place)
        for key in ["go", "lean"] { layer.removeAnimation(forKey: key); arrow.removeAnimation(forKey: key) }
        if isStill, !isFirst { layer.add(.fade(from: 0, to: layer.opacity, 0.2), forKey: "fade") }
        guard glide.duration > 0 else { return 0 }
        let frames = max(8, Int(glide.duration * 120)), times = (0...frames).map { Double($0) / Double(frames) }
        func run(_ part: CALayer, _ key: String, _ path: String, _ values: [Any]) {
            let a = CAKeyframeAnimation(keyPath: path)
            (a.values, a.duration, a.calculationMode) = (values, glide.duration, .linear)
            part.add(a, forKey: key)
        }
        run(layer, "go", "position", times.map { NSValue(point: CGPoint(glide.place(at: $0))) })
        // It leans into the way like something with a little weight.
        run(arrow, "lean", "transform.rotation.z", times.map { max(-1, min(1, glide.velocity(at: $0).x / 3_000)) * 0.2 })
        return glide.duration
    }

    // MARK: What it does there

    private func play(_ gesture: SessionState.Cursor.Gesture, after delay: Double, _ isStill: Bool) {
        let start = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        func run(_ part: CALayer, _ key: String, _ path: String, _ values: [Double], _ duration: Double, at times: [NSNumber]? = nil, after wait: Double = 0) {
            let a = CAKeyframeAnimation(keyPath: path)
            (a.values, a.keyTimes, a.duration, a.beginTime, a.fillMode) = (values, times, duration, start + wait, .backwards)
            a.timingFunctions = values.dropFirst().map { _ in CAMediaTimingFunction(name: .easeOut) }
            part.add(a, forKey: path == "opacity" ? key : key + "." + path)
        }
        // One press may follow the other before the first is over. The arrow goes on from the size it has.
        let size = arrow.presentation()?.value(forKeyPath: "transform.scale.x") as? Double ?? 1, isPressing = arrow.animation(forKey: "press.transform.scale") != nil
        for ripple in ripples { for key in ["ripple", "ripple.transform.scale"] { ripple.removeAnimation(forKey: key) } }
        hold(gesture, at: start)
        // With reduced motion a gesture only changes how the pointer looks, and nothing travels or grows.
        guard gesture == .press || gesture == .drag else {
            if isPressing, abs(size - 1) > 0.01 {
                let back = CABasicAnimation(keyPath: "transform.scale")
                (back.fromValue, back.toValue, back.duration, back.timingFunction) = (size, 1, 0.16, CAMediaTimingFunction(name: .easeOut))
                arrow.add(back, forKey: "press.transform.scale")
            }
            return
        }
        for (i, ripple) in ripples.enumerated() where gesture == .press {
            run(ripple, "ripple", "opacity", [0, 0.9, 0], 0.5, at: [0, 0.05, 1], after: Double(i) * 0.09)
            if !isStill { run(ripple, "ripple", "transform.scale", [0.3, 2.4 - Double(i) * 0.6], 0.5, after: Double(i) * 0.09) }
        }
        // Down with the button, and back a touch too far before it settles.
        if !isStill { run(arrow, "press", "transform.scale", [delay > 0 ? 1 : size, 0.78, 1.05, 1], 0.4, at: [0, 0.25, 0.7, 1]) }
    }

    /// The small sign beside the arrow, for what goes on for a while.
    private func hold(_ gesture: SessionState.Cursor.Gesture?, at start: Double? = nil) {
        let sign = gesture.flatMap { signs[$0] }
        for one in signs.values { one.opacity = one === sign ? 1 : 0 }
        guard tag.opacity != (sign == nil ? 0 : 1) else { return }
        let fade = CABasicAnimation.fade(from: tag.opacity, to: sign == nil ? 0 : 1, 0.15)
        if sign != nil, let start { (fade.beginTime, fade.fillMode) = (start, .backwards) }
        tag.opacity = sign == nil ? 0 : 1
        tag.add(fade, forKey: "tag")
    }

    /// Something is going on, also while the arrow stands still and the model thinks.
    private func breathe(_ isAlive: Bool) {
        guard isAlive != (halo.animation(forKey: "breathe") != nil) else { return }
        guard isAlive else {
            // Out of whatever it is in the middle of, in the time the arrow takes to step back.
            let now = halo.presentation()?.opacity ?? halo.opacity
            halo.removeAnimation(forKey: "breathe")
            return halo.add(.fade(from: now, to: halo.opacity, 0.2), forKey: "rest")
        }
        let now = halo.presentation()?.opacity ?? halo.opacity
        halo.removeAnimation(forKey: "rest")
        let breath = CABasicAnimation(keyPath: "opacity")
        (breath.fromValue, breath.toValue, breath.duration, breath.autoreverses, breath.repeatCount, breath.isRemovedOnCompletion) = (0.35, 0.9, 1.1, true, .infinity, false)
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        // Also into it without a jump: first to where a breath begins.
        if abs(now - halo.opacity) > 0.02 {
            halo.add(.fade(from: now, to: halo.opacity, 0.2), forKey: "rest")
            breath.beginTime = halo.convertTime(CACurrentMediaTime(), from: nil) + 0.2
        }
        halo.add(breath, forKey: "breathe")
    }

    // MARK: Pictures

    private static let pill = CGRect(x: 19, y: 20, width: 30, height: 18)

    private static func glow() -> CALayer {
        let glow = CAGradientLayer(), color = NSColor(Paint.agent.fill)
        glow.type = .radial
        glow.colors = [0.5, 0.18, 0].map { color.withAlphaComponent($0).cgColor }
        (glow.startPoint, glow.endPoint) = (CGPoint(x: 0.5, y: 0.5), CGPoint(x: 1, y: 1))
        glow.frame = CGRect(x: -22, y: -22, width: 60, height: 60)
        glow.opacity = 0.35
        return glow
    }

    private static func dots() -> CALayer {
        let all = CALayer()
        for x in [-7.0, 0, 7] { all.addSublayer(Words.shape(CGPath(ellipseIn: CGRect(x: pill.midX + x - 2, y: pill.midY - 2, width: 4, height: 4), transform: nil), fill: .white)) }
        return all
    }

    private static func chevrons() -> CALayer {
        let path = CGMutablePath()
        for s in [-1.0, 1] { path.addLines(between: [CGPoint(x: pill.midX - 3.5, y: pill.midY + s * 2), CGPoint(x: pill.midX, y: pill.midY + s * 5.5), CGPoint(x: pill.midX + 3.5, y: pill.midY + s * 2)]) }
        return Words.shape(path, stroke: .white, width: 2)
    }

    private static func grip() -> CALayer {
        let all = CALayer()
        for x in [-5.0, 0, 5] { for y in [-2.5, 2.5] { all.addSublayer(Words.shape(CGPath(ellipseIn: CGRect(x: pill.midX + x - 1.3, y: pill.midY + y - 1.3, width: 2.6, height: 2.6), transform: nil), fill: .white)) } }
        return all
    }
}

/// The arrow that stands for the agent everywhere: on the screen, in the bar, and beside its words. The logo has a pointer of its own, which dives.
@MainActor enum Pointer {
    /// The tip is at zero, and it fits a square of `size`.
    nonisolated static func path(_ size: Double) -> CGPath {
        let k = size / 24, path = CGMutablePath(), corners = [CGPoint(x: 23.2 * k, y: 9.2 * k), CGPoint(x: 12.6 * k, y: 12.6 * k), CGPoint(x: 9.2 * k, y: 23.2 * k), CGPoint(x: 0, y: 0)]
        path.move(to: CGPoint(x: 11.6 * k, y: 4.6 * k))
        for (i, r) in [2.4, 1.6, 2.4, 1.5].enumerated() { path.addArc(tangent1End: corners[i], tangent2End: corners[(i + 1) % 4], radius: r * k) }
        path.closeSubpath()
        return path
    }

    fileprivate static func arrow() -> CALayer {
        let arrow = CALayer(), path = path(24), rim = Words.shape(path, fill: .white, stroke: .white, width: 4)
        cast(rim)
        for part in [rim, Words.shape(path, fill: NSColor(Paint.agent.fill))] { arrow.addSublayer(part) }
        return arrow
    }

    static func cast(_ shape: CAShapeLayer) {
        (shape.shadowPath, shape.shadowOpacity, shape.shadowRadius, shape.shadowOffset) = (shape.path, 0.26, 5, CGSize(width: 0, height: 2))
    }
}
