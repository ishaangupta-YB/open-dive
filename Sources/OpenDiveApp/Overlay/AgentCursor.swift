import AppKit
import OpenDiveCore

/// Where the agent works: a ring with a point in the middle, which is no pointer the system has. It glides to the next
/// place and shows there what is done, once. After that it rests, and nothing runs.
@MainActor final class AgentCursor {
    let layer = CALayer()
    private let ring = CALayer(), dot: CALayer, caret: CALayer, grip: CALayer, ripple: CALayer, chevrons: [CALayer]
    private var last: SessionState.Cursor?

    init() {
        let agent = NSColor(Paint.agent.fill), light = NSColor(Paint.agent.ink)
        func circle(_ r: Double) -> CGPath { CGPath(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r), transform: nil) }
        /// In our colour with a light rim, to show on anything.
        func rimmed(_ path: CGPath, _ width: Double) -> CALayer {
            let both = CALayer()
            for (color, w) in [(light, width + 3), (agent, width)] { both.addSublayer(Words.shape(path, stroke: color, width: w)) }
            return both
        }
        ripple = rimmed(circle(13), 3)
        grip = Words.shape(circle(11), fill: agent.withAlphaComponent(0.55))
        dot = Words.shape(circle(3), fill: agent, stroke: light, width: 1.5)
        caret = rimmed(.line([CGPoint(x: 0, y: -5.5), CGPoint(x: 0, y: 5.5)]), 3)
        chevrons = [-1.0, 1].map { s in rimmed(.line([CGPoint(x: -6, y: s * 21), CGPoint(x: 0, y: s * 27), CGPoint(x: 6, y: s * 21)]), 3.5) }
        for part in [Words.shape(circle(19), fill: agent.withAlphaComponent(0.16)), rimmed(circle(13), 4)] { ring.addSublayer(part) }
        for part in [ripple, ring, grip, dot, caret] + chevrons { layer.addSublayer(part) }
        for part in [ripple, grip, caret] + chevrons { part.opacity = 0 }
        layer.opacity = 0
    }

    func show(_ new: SessionState.Cursor?, isWaiting: Bool, isStill: Bool) {
        let old = last, opacity: Float = new == nil ? 0 : isWaiting ? 0.45 : 1
        last = new
        if layer.opacity != opacity {
            layer.add(.fade(from: layer.presentation()?.opacity ?? layer.opacity, to: opacity, 0.2), forKey: "fade")
            layer.opacity = opacity
        }
        guard let new, new != old else { return }
        let arrival = go(to: CGPoint(new.at), isFirst: old == nil, isStill)
        let isHolding: Float = new.gesture == .drag ? 1 : 0
        if grip.opacity != isHolding { grip.add(.fade(from: grip.opacity, to: isHolding, 0.12), forKey: "grip"); grip.opacity = isHolding }
        play(new.gesture, after: arrival, isStill)
    }

    /// Seconds until it is there.
    private func go(to place: CGPoint, isFirst: Bool, _ isStill: Bool) -> Double {
        let from = layer.presentation()?.position ?? layer.position, dx = place.x - from.x, dy = place.y - from.y, way = hypot(dx, dy)
        layer.position = place
        guard !isFirst, way > 0.5 else { return 0 }
        guard !isStill else {
            layer.removeAnimation(forKey: "go")
            layer.add(.fade(from: 0, to: layer.opacity, 0.2), forKey: "fade")
            return 0
        }
        let go = CAKeyframeAnimation(keyPath: "position"), path = CGMutablePath(), bow = min(0.12, 40 / way)
        path.move(to: from)
        path.addQuadCurve(to: place, control: CGPoint(x: from.x + dx / 2 + dy * bow, y: from.y + dy / 2 - dx * bow))
        go.path = path
        go.duration = min(max(way / 1_800, 0.16), 0.42)
        go.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        layer.add(go, forKey: "go")
        return go.duration
    }

    private func play(_ gesture: SessionState.Cursor.Gesture, after delay: Double, _ isStill: Bool) {
        for (part, key) in [(ripple, "ripple"), (ring, "press"), (caret, "type"), (dot, "type")] + chevrons.map({ ($0, "scroll") }) { part.removeAnimation(forKey: key) }
        let start = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        func run(_ part: CALayer, _ key: String, _ path: String, _ values: [Double], _ duration: Double, at times: [NSNumber]? = nil) {
            let a = CAKeyframeAnimation(keyPath: path)
            a.values = values
            a.keyTimes = times
            a.duration = duration
            a.beginTime = start
            a.fillMode = .backwards
            part.add(a, forKey: path == "opacity" ? key : key + "." + path)
        }
        // With reduced motion a gesture only changes how the cursor looks, and nothing travels or grows.
        switch gesture {
        case .move, .drag: break
        case .press:
            run(ripple, "ripple", "opacity", [0.9, 0], 0.45)
            if !isStill {
                run(ripple, "ripple", "transform.scale", [1, 2.3], 0.45)
                run(ring, "press", "transform.scale", [1, 0.72, 1], 0.28)
            }
        case .type:
            run(caret, "type", "opacity", [1, 1, 0.15, 1, 0.15, 1, 0], 1.4)
            run(dot, "type", "opacity", [0, 0, 1], 1.4, at: [0, 0.97, 1])
        case .scroll:
            for (chevron, s) in zip(chevrons, [-1.0, 1]) {
                run(chevron, "scroll", "opacity", [0, 1, 1, 0], 0.7)
                if !isStill { run(chevron, "scroll", "transform.translation.y", [0, s * 7], 0.7) }
            }
        }
    }
}
