import Foundation
import OpenDiveCore

/// A screen of a real app as `eval/divemac` saved it: the list of elements, and the picture as the app would send it.
public struct SavedScreen: Decodable, Sendable {
    public var name: String, app: AppInfo, elements: [UIElement], isPartial: Bool, notes: [String], moreAbove: [Int], moreBelow: [Int]
    /// Of the picture that is sent. Nil when none was given.
    public var sent: Viewport?
    /// The size of the sheet with the controls without a name, when there is one.
    public var signs: Size?

    /// What a model gets from the app at such a moment.
    public func snapshot(picture: Data?, signs sheet: Data? = nil, type: String = "image/jpeg") -> Snapshot {
        let shot = sent.flatMap { view in picture.map { Screenshot(data: $0, mimeType: type, viewport: view) } }
        var s = Snapshot(generation: elements.first?.id.generation ?? 1, app: app, elements: elements, screenshot: shot, isPartial: isPartial, notes: notes)
        (s.moreAbove, s.moreBelow) = (Set(moreAbove), Set(moreBelow))
        if let signs, let sheet { s.signs = SignSheet(data: sheet, mimeType: type, size: signs) }
        return s
    }
}

/// One thing to do or to answer on a saved screen. What is right was written down by code or by a person who looked, never by a model.
public struct ScreenItem: Codable, Sendable, Hashable {
    public var id: String, screen: String
    /// "Click the button that prints the message", or a question.
    public var ask: String
    /// Where a click is right, in points on the screen. Nil for a question.
    public var frame: [Double]?
    /// Kinds to report apart, such as "named", "nameless", "dialog".
    public var tags: [String]
    /// One of them has to be in the answer, and none of `wrong`. Case, spaces and typographic signs do not count.
    public var answers: [String]?, wrong: [String]?
}

/// What came of one item.
public struct ScreenResult: Codable, Sendable, Hashable {
    public enum Verdict: String, Codable, Sendable { case right, wrong
        /// It did something else than asked: spoke, waited, or said that it is not there.
        case nothing
        /// The request failed. Counts for nothing, and is asked again.
        case broken
    }
    public var id: String, run: Int, verdict: Verdict, said: String, seconds: Double, input = 0, output = 0
    public init(id: String, run: Int, verdict: Verdict, said: String, seconds: Double) { (self.id, self.run, self.verdict, self.said, self.seconds) = (id, run, verdict, said, seconds) }
}

public enum ScreenScore {
    /// Only the first thing a model does counts: in the app it would happen.
    public static func judge(_ item: ScreenItem, _ action: Action?, _ text: String, on screen: SavedScreen) -> (ScreenResult.Verdict, String) {
        if let answers = item.answers {
            let said = plain(text)
            guard !said.isEmpty else { return (.nothing, action.map { "\($0)" } ?? "") }
            return (answers.contains { has(said, plain($0)) } && !(item.wrong ?? []).contains { has(said, plain($0)) } ? .right : .wrong, text)
        }
        guard let f = item.frame, f.count == 4 else { return (.broken, "the item has no place") }
        guard case .click(let target, let button, _, _)? = action else { return (.nothing, action.map { "\($0)" } ?? text) }
        var place: Point<ScreenSpace>?
        switch target {
        case .point(let p): place = p
        case .element(let id): if let frame = screen.elements.first(where: { $0.id == id })?.frame { place = Point(x: frame.minX + frame.size.width / 2, y: frame.minY + frame.size.height / 2) }
        }
        guard let place else { return (.wrong, "an element without a place") }
        let truth = Rect<ScreenSpace>(x: f[0], y: f[1], width: f[2], height: f[3])
        return (button == .left && truth.contains(place) ? .right : .wrong, "\(Int(place.x)), \(Int(place.y))")
    }

    static func plain(_ s: String) -> String {
        let folded = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US")).replacing(",", with: "").replacing("’", with: "'").replacing("\u{2011}", with: "-").replacing("*", with: "")
        return folded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    /// Whole words: 12 is not in 4120.
    private static func has(_ text: String, _ part: String) -> Bool {
        guard !part.isEmpty else { return false }
        for range in text.ranges(of: part) {
            let before = range.lowerBound == text.startIndex ? nil : text[text.index(before: range.lowerBound)], after = range.upperBound == text.endIndex ? nil : text[range.upperBound]
            if !joins(before, part.first!), !joins(after, part.last!) { return true }
        }
        return false
    }
    private static func joins(_ outer: Character?, _ inner: Character) -> Bool { outer.map { ($0.isLetter || $0.isNumber) && (inner.isLetter || inner.isNumber) } ?? false }

    /// Asks one item the way the app asks: the same words before it, the same list, the same picture.
    public static func ask(_ item: ScreenItem, run: Int, on screen: SavedScreen, picture: Data?, signs: Data? = nil, _ model: any ModelClient) async -> ScreenResult {
        let start = ContinuousClock.now, words = item.answers == nil ? item.ask : item.ask + " Only answer, change nothing."
        var text = "", action: Action?, usage = TokenUsage(), problem: String?
        do {
            events: for try await event in model.next([.user(words), .observation(screen.snapshot(picture: picture, signs: signs))]) {
                switch event {
                case .text(let more): text += more
                case .action(let new, _): action = new; break events
                case .finished(let summary): text += summary
                case .rejected(let why): problem = nil; text = why; break events
                case .usage(let more): usage = usage + more
                default: break
                }
            }
        } catch { problem = "\(error)" }
        let (verdict, said) = problem.map { (.broken, $0) } ?? judge(item, action, text, on: screen)
        var result = ScreenResult(id: item.id, run: run, verdict: verdict, said: String(said.prefix(2000)), seconds: (ContinuousClock.now - start) / .seconds(1))
        (result.input, result.output) = (usage.input, usage.output)
        return result
    }

    /// Shares with their intervals, all together and by tag. Broken requests are counted, and count for nothing.
    public static func report(_ items: [ScreenItem], _ results: [ScreenResult]) -> String {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }), good = results.filter { $0.verdict != .broken && byID[$0.id] != nil }
        func line(_ name: String, _ some: [ScreenResult]) -> String {
            let right = some.count { $0.verdict == .right }, between = Statistics.wilson(right, of: some.count)
            let share = { (v: Double) in "\(Int((v * 100).rounded()))%" }
            return "| \(name) | \(right) of \(some.count) | \(some.isEmpty ? "" : share(Double(right) / Double(some.count))) | \(share(between.lowerBound)) to \(share(between.upperBound)) | \(some.count { $0.verdict == .nothing }) |"
        }
        var lines = ["| | right | share | 95% interval | did something else |", "|---|---|---|---|---|"]
        lines.append(line("targets", good.filter { byID[$0.id]!.answers == nil }))
        lines.append(line("questions", good.filter { byID[$0.id]!.answers != nil }))
        for tag in Set(items.flatMap(\.tags)).sorted() { lines.append(line(tag, good.filter { byID[$0.id]!.tags.contains(tag) })) }
        let seconds = good.map(\.seconds)
        lines.append("\nMedian \(String(format: "%.1f", Statistics.percentile(seconds, 50) ?? 0)) s for an answer. Failed requests that count for nothing: \(results.count - good.count). Never asked: \(Set(items.map(\.id)).subtracting(good.map(\.id)).count).")
        return lines.joined(separator: "\n")
    }
}
