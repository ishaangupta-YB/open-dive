extension Snapshot {
    /// Equal for two screens that look alike, including on canvases. For noticing that a task goes in circles.
    func looks(with pixels: Fingerprint?) -> Int {
        var h = Hasher()
        h.combine(app)
        h.combine(pixels)
        for var e in elements {
            e.id = ElementID(generation: 0, index: 0)
            h.combine(e)
        }
        return h.finalize()
    }

    /// Everything visible except generation numbers, for spotting whether an action had any effect.
    func looksSame(as other: Snapshot) -> Bool {
        app == other.app && elements.count == other.elements.count && zip(elements, other.elements).allSatisfy {
            var b = $1
            b.id = $0.id
            return $0 == b
        }
    }
}
