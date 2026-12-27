/// A window reduced to a small grid of brightness values. Enough to see that something changed where
/// accessibility says nothing, too coarse to read.
public struct Fingerprint: Hashable, Sendable {
    public let area: Rect<ScreenSpace>
    public let columns: Int, rows: Int
    /// Mean brightness per cell, row by row from the top left.
    public let cells: [UInt8]

    public init?(area: Rect<ScreenSpace>, columns: Int, rows: Int, cells: [UInt8]) {
        guard columns > 0, rows > 0, cells.count == columns * rows, !area.size.isEmpty else { return nil }
        self.area = area
        self.columns = columns
        self.rows = rows
        self.cells = cells
    }

    /// Smaller differences are compression noise and antialiasing.
    static let threshold = 6

    func changedCells(from old: Fingerprint) -> Set<Int>? {
        guard area == old.area, columns == old.columns, rows == old.rows else { return nil }
        return Set(cells.indices.filter { abs(Int(cells[$0]) - Int(old.cells[$0])) > Self.threshold })
    }

    /// Whether something else is at `p` now. Where the picture never rests, such as in a video, nobody can tell, so that is no.
    func hasNewContent(at p: Point<ScreenSpace>, since old: Fingerprint?, restlessSince earlier: Fingerprint?) -> Bool {
        guard let old, let changed = changedCells(from: old) else { return false }
        let w = area.size.width / Double(columns), h = area.size.height / Double(rows)
        let around = cells(touching: Rect(x: p.x - w / 2, y: p.y - h / 2, width: w, height: h))
        return !changed.intersection(around).subtracting(earlier.flatMap(changedCells) ?? []).isEmpty
    }

    func cells(touching r: Rect<ScreenSpace>) -> Set<Int> {
        let w = area.size.width / Double(columns), h = area.size.height / Double(rows)
        return Set(cells.indices.filter { i in
            Rect<ScreenSpace>(x: area.minX + Double(i % columns) * w, y: area.minY + Double(i / columns) * h, width: w, height: h).intersection(r) != nil
        })
    }
}

/// Decides whether pixels show an effect that accessibility missed.
struct VisualBaseline: Sendable {
    let before: Fingerprint
    /// Cells that were already changing on their own, such as a video or a clock.
    let restless: Set<Int>
    /// The control itself. It lights up under the pointer whether or not the click did anything.
    let target: Rect<ScreenSpace>?

    init?(earlier: Fingerprint?, now: Fingerprint?, target: Rect<ScreenSpace>?) {
        guard let earlier, let now, let restless = now.changedCells(from: earlier) else { return nil }
        before = now
        self.restless = restless
        self.target = target
    }

    func shows(changeIn after: Fingerprint?) -> Bool {
        guard let after, let changed = after.changedCells(from: before) else { return false }
        return !changed.subtracting(restless).subtracting(target.map { before.cells(touching: $0) } ?? []).isEmpty
    }

    /// The control looks different, and nothing else does. No proof: the pointer rests on it.
    func showsOnlyTarget(changedIn after: Fingerprint?) -> Bool {
        guard let after, let target, let changed = after.changedCells(from: before) else { return false }
        let own = before.cells(touching: target), all = changed.subtracting(restless)
        return !all.isEmpty && all.isSubset(of: own)
    }
}
