/// What a click really hit and what was different afterwards. For the model, instead of "Done": it once pressed "Refresh" beside
/// a printer without a name, read "Done" and told the person that it had printed.
public struct Effect: Sendable, Hashable, Codable {
    /// Role and name of what the step reached, as the screen gives them. Nil when it reached nothing that has a name or a role.
    public var hit: String?
    /// The most telling differences. Cleaned, with every word from the screen in quotes.
    public var changes: [String]
    /// The model named what was hit, so it is what it meant. False after a click at a coordinate or on something nameless: then
    /// only a look at the next screen can tell.
    public var isCertain: Bool
    public init(hit: String? = nil, changes: [String] = [], isCertain: Bool = true) { (self.hit, self.changes, self.isCertain) = (hit, changes, isCertain) }

    /// "Clicked Button "Refresh". Changed: text "Refreshed." appeared."
    public func words(_ action: Action) -> String {
        let verb = switch action {
        case .click(_, .right, _, _): "Opened the menu of"
        case .click(_, _, let count, _): count > 1 ? "Double-clicked" : "Clicked"
        case .drag: "Dragged"
        case .key: "Pressed the key"
        default: "Did it"
        }
        let what = if case .key = action { "" } else { " " + (hit ?? "a spot where nothing is listed") }
        return "\(verb)\(what). Changed: \(changes.isEmpty ? "only the picture" : changes.joined(separator: "; "))."
    }

    static func name(_ e: UIElement) -> String {
        let label = ScreenText.clean(e.label, limit: 60)
        return "\(e.role) \"\(label)\"" + (label.isEmpty ? e.hint.map { " (hint: \"\($0)\")" } ?? "" : "")
    }

    /// The differences, the most telling first, and the rest as a number.
    static func changes(from a: Snapshot, to b: Snapshot, most: Int = 3) -> [String] {
        func quoted(_ s: String, _ limit: Int = 80) -> String { "\"\(ScreenText.clean(s, limit: limit))\"" }
        var out: [String] = []
        if a.app.processID != b.app.processID || a.app.bundleID != b.app.bundleID { return ["\(quoted(b.app.name, 40)) is in front now, with the window \(quoted(b.app.windowTitle))"] }
        if a.app.windowID != b.app.windowID || a.app.windowTitle != b.app.windowTitle { out.append("the window is now \(quoted(b.app.windowTitle))") }
        else if a.app.url != b.app.url, let url = b.app.url { out.append("the page is now \(quoted(url, 120))") }

        struct Kind: Hashable { var role: String, label: String }
        func groups(_ s: Snapshot) -> [Kind: [UIElement]] { Dictionary(grouping: s.elements) { Kind(role: $0.role, label: $0.label) } }
        let old = groups(a), new = groups(b)
        /// Higher tells more.
        func weight(_ e: UIElement) -> Int {
            switch e.role {
            case "Sheet", "Dialog", "Alert", "Menu": 5
            case "StaticText", "Heading": e.label.isEmpty && (e.value ?? "").isEmpty ? 0 : 4
            case "Group", "ScrollArea", "ScrollBar", "Splitter", "Image", "Row", "Cell", "Column": e.label.isEmpty ? 0 : 1
            default: e.label.isEmpty ? 1 : 3
            }
        }
        func name(_ e: UIElement) -> String { e.role == "StaticText" ? "text " + quoted(e.label.isEmpty ? e.value ?? "" : e.label) : Self.name(e) }
        var found: [(weight: Int, place: Int, text: String)] = []
        for e in b.elements {
            let kind = Kind(role: e.role, label: e.label), before = old[kind]?.count ?? 0
            // Of several alike the last ones count as new.
            guard let place = new[kind]?.firstIndex(where: { $0.id == e.id }) else { continue }
            if place >= before { found.append((weight(e) * 2 + 1, e.id.index, "\(name(e)) appeared")); continue }
            guard let was = old[kind]?[place], !e.isSecure else { continue }
            if was.value != e.value { found.append((7, e.id.index, "\(name(e)) is now \(quoted(e.value ?? ""))")) }
            else if was.isSelected != e.isSelected, e.isSelected { found.append((6, e.id.index, "\(name(e)) is selected")) }
            else if was.isEnabled != e.isEnabled { found.append((3, e.id.index, "\(name(e)) is \(e.isEnabled ? "enabled" : "disabled")")) }
            else if was.isFocused != e.isFocused, e.isFocused { found.append((5, e.id.index, "\(name(e)) has the keyboard")) }
        }
        // What an incomplete reading does not list may still be there.
        if !b.isPartial {
            for e in a.elements {
                let kind = Kind(role: e.role, label: e.label)
                if let place = old[kind]?.firstIndex(where: { $0.id == e.id }), place >= new[kind]?.count ?? 0 { found.append((weight(e) * 2, e.id.index, "\(name(e)) is gone")) }
            }
        }
        found = found.filter { $0.weight > 1 }.sorted { ($1.weight, $0.place) < ($0.weight, $1.place) }
        let room = max(1, most - out.count), more = found.count - room
        return out + found.prefix(room).map(\.text) + (more > 0 ? ["\(more) more \(more == 1 ? "change" : "changes")"] : [])
    }
}

extension StepOutcome {
    /// It was sent, and something came of it. Whether that was what was meant is another question: see `Effect.isCertain`.
    public var worked: Bool { switch self { case .verified, .changed: true; case .unverified, .interrupted, .refused, .failed: false } }
}

extension UIElement {
    /// For something without a name: what else the app says about it. Untrusted like every word of the screen, and never a reason to
    /// ask less: the policy reads all hints anyway.
    public var hint: String? {
        guard label.allSatisfy(\.isWhitespace) else { return nil }
        // "_NS:42" and long numbers are made by a tool and tell nobody anything.
        return hints.lazy.map { ScreenText.clean($0, limit: 60) }.first { $0.contains(where: \.isLetter) && !$0.hasPrefix("_NS:") && $0.count { $0.isNumber } * 2 < $0.count }
    }
}
