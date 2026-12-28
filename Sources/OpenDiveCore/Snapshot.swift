import Foundation

/// What an element of a file manager stands for. The same name can stand in the list and in the sidebar, and be two places.
public enum FileEntry: Hashable, Sendable, Codable {
    /// `in` is the name of the folder that holds it: a list may show several.
    case file(in: String), folder(in: String), sidebar
}

/// Something our own steps have moved, as the disk tells it and not the screen.
public struct FileMove: Hashable, Sendable, Codable {
    /// Only ever grows.
    public var id: Int
    public var name: String, isFolder: Bool
    /// Folders. `now` is nil when it is not known where it went.
    public var from: String, now: String?
    public init(id: Int, name: String, isFolder: Bool, from: String, now: String?) {
        (self.id, self.name, self.isFolder, self.from, self.now) = (id, name, isFolder, from, now)
    }
}

public struct UIElement: Hashable, Sendable, Codable {
    public var id: ElementID
    public var parent: Int?
    /// Accessibility role without the AX prefix, for example "Button".
    public var role: String
    /// For example "SearchField". Empty when the app gives none.
    public var subrole: String
    public var label: String
    /// Everything else the app says about it: description, help, developer identifier. Shown to the
    /// model only for something without a name, as `hint`. The policy reads it, because a button's label may hide what the button does.
    public var hints: [String]
    /// Always nil for secure fields. The driver must not read the value at all.
    public var value: String?
    public var frame: Rect<ScreenSpace>?
    public var isEnabled: Bool
    public var isFocused: Bool
    public var isSecure: Bool
    /// The button Return presses.
    public var isDefault: Bool
    /// Chosen in a list, table or row of tabs.
    public var isSelected: Bool
    /// Nil for everything that is no entry of a file manager.
    public var entry: FileEntry?

    public init(id: ElementID, parent: Int? = nil, role: String, subrole: String = "", label: String = "", hints: [String] = [], value: String? = nil,
                frame: Rect<ScreenSpace>? = nil, isEnabled: Bool = true, isFocused: Bool = false, isSecure: Bool = false, isDefault: Bool = false, isSelected: Bool = false, entry: FileEntry? = nil) {
        self.id = id
        self.parent = parent
        self.role = role
        self.subrole = subrole
        self.label = label
        self.hints = hints
        self.value = isSecure ? nil : value
        self.frame = frame
        self.isEnabled = isEnabled
        self.isFocused = isFocused
        self.isSecure = isSecure
        self.isDefault = isDefault
        self.isSelected = isSelected
        self.entry = entry
    }
}

extension [UIElement] {
    /// Without some of them, and numbered anew from zero: the policy and much else take an element's index for its place, and
    /// its parent's too. A child of one that goes belongs to the nearest parent that stays. `kept` are the old places.
    public func leavingOut(_ drop: (UIElement) -> Bool) -> (elements: [UIElement], kept: [Int]) {
        var kept: [Int] = [], new: [Int?] = []
        for (i, e) in enumerated() {
            if drop(e) { new.append(nil) } else { new.append(kept.count); kept.append(i) }
        }
        func place(of parent: Int?) -> Int? {
            var next = parent
            for _ in 0..<count {
                guard let i = next, indices.contains(i) else { return nil }
                if let n = new[i] { return n }
                next = self[i].parent
            }
            return nil
        }
        return (kept.enumerated().map { n, i in
            var e = self[i]
            e.id = ElementID(generation: e.id.generation, index: n)
            e.parent = place(of: e.parent)
            return e
        }, kept)
    }

    /// Every index is the element's place, and every parent is there.
    public var isNumberedByPlace: Bool { enumerated().allSatisfy { i, e in e.id.index == i && e.parent.map(indices.contains) ?? true } }
}

public struct AppInfo: Hashable, Sendable, Codable {
    public var bundleID: String
    public var name: String
    public var windowTitle: String
    /// Page address when the app is a browser and exposes it.
    public var url: String?
    /// Zero when the driver cannot tell.
    public var processID: Int32
    public var windowID: UInt32
    public init(bundleID: String, name: String, windowTitle: String = "", url: String? = nil, processID: Int32 = 0, windowID: UInt32 = 0) {
        self.bundleID = bundleID
        self.name = name
        self.windowTitle = windowTitle
        self.url = url
        self.processID = processID
        self.windowID = windowID
    }

    /// Titles count too: a browser keeps its window when the page behind it is swapped. Only a count of unread
    /// messages may differ, and only when the window and the address are known to be the same.
    public func isSameWindow(as other: AppInfo) -> Bool {
        guard bundleID == other.bundleID, processID == other.processID, windowID == other.windowID else { return false }
        return windowTitle == other.windowTitle || windowID != 0 && url == other.url && Volatile.isSameTitle(windowTitle, other.windowTitle)
    }
}

public struct Screenshot: Sendable, Hashable {
    public var data: Data
    public var mimeType: String
    public var viewport: Viewport
    public init(data: Data, mimeType: String, viewport: Viewport) {
        self.data = data
        self.mimeType = mimeType
        self.viewport = viewport
    }
}

/// What the agent knew at one moment. Every action is authorised against exactly one snapshot.
public struct Snapshot: Sendable, Hashable {
    public var generation: Int
    public var app: AppInfo
    public var elements: [UIElement]
    public var screenshot: Screenshot?
    /// The controls without a name, enlarged. Nil when there are none, or no picture.
    public var signs: SignSheet?
    /// Some process is reading a password, so keys must not be sent anywhere.
    public var isSecureInputActive: Bool
    /// Part of the window could not be read, so what is missing here proves nothing.
    public var isPartial: Bool
    /// What the driver wants the model to know, such as a withheld screenshot. Written by us, never by the screen.
    public var notes: [String]
    /// Where a list or page goes on beyond what is listed: the index of its first listed element when there is more
    /// above, and of its last when there is more below. Without this a model takes what it sees for all there is.
    public var moreAbove: Set<Int> = [], moreBelow: Set<Int> = []
    /// What our steps have moved, and where it is now. The driver lists all it knows, the runner keeps those of this task.
    public var moves: [FileMove] = []
    /// What a model calls each element, by index. Empty means by index itself. See `takeNumbers`.
    public private(set) var numbers: [Int: Int] = [:]
    /// When it was read. Tells how far a clock on the screen may have moved since.
    public var takenAt: ContinuousClock.Instant

    public init(generation: Int, app: AppInfo, elements: [UIElement], screenshot: Screenshot? = nil,
                isSecureInputActive: Bool = false, isPartial: Bool = false, notes: [String] = [], takenAt: ContinuousClock.Instant = .now) {
        self.generation = generation
        self.app = app
        self.elements = elements
        self.screenshot = screenshot
        self.isSecureInputActive = isSecureInputActive
        self.isPartial = isPartial
        self.notes = notes
        self.takenAt = takenAt
    }

    /// The number a model knows an element by.
    public func number(of e: UIElement) -> Int { numbers[e.id.index] ?? e.id.index }
    public func element(numbered n: Int) -> UIElement? { elements.first { number(of: $0) == n } }

    /// Gives what was on the last screen the number it had there, and everything else one that was never used. A model
    /// sometimes takes a number from an older screen. It then means the same thing or nothing, and never something else:
    /// one file was moved to the wrong folder because its number had been another file's a moment before.
    mutating func takeNumbers(from last: Snapshot?, next: inout Int) {
        struct Kind: Hashable { var role: String, subrole: String, label: String }
        func kinds(_ s: Snapshot) -> [Kind: [UIElement]] { Dictionary(grouping: s.elements) { Kind(role: $0.role, subrole: $0.subrole, label: $0.label) } }
        numbers = [:]
        if let last, app.isSameWindow(as: last.app) {
            let before = kinds(last)
            for (kind, now) in kinds(self) {
                guard let then = before[kind] else { continue }
                if now.count == 1, then.count == 1, !kind.label.isEmpty { numbers[now[0].id.index] = last.number(of: then[0]); continue }
                // One of many alike, or without a name: what stands in its row tells which it is, and if that does not, its place.
                func row(_ e: UIElement, _ s: Snapshot) -> [String] { s.neighbours(of: e).flatMap { [$0.role, $0.label, $0.value ?? ""] } }
                let old = Dictionary(grouping: then) { row($0, last) }, new = now.map { row($0, self) }
                let times = new.reduce(into: [:]) { $0[$1, default: 0] += 1 }
                for (e, mine) in zip(now, new) {
                    let same = old[mine] ?? [], isAlone = !mine.isEmpty && same.count == 1 && times[mine] == 1
                    if let hit = isAlone ? same[0] : same.first(where: { $0.frame == e.frame && e.frame != nil }) { numbers[e.id.index] = last.number(of: hit) }
                }
            }
        }
        for e in elements where numbers[e.id.index] == nil { numbers[e.id.index] = next; next += 1 }
    }

    /// After scrolling away from `old`: whether something new came up and nothing that scrolled is still there. Then a part
    /// lies in between that nobody has seen. Found by the gate: a list 700 high was scrolled by 800, fifteen rows were
    /// skipped, and the highest total was among them.
    func hasGap(after old: Snapshot) -> Bool {
        guard app.isSameWindow(as: old.app), !old.moreBelow.isEmpty || !old.moreAbove.isEmpty else { return false }
        struct Kind: Hashable { var role: String, label: String }
        func singles(_ s: Snapshot) -> [Kind: UIElement] {
            Dictionary(grouping: s.elements.filter { !$0.label.isEmpty }) { Kind(role: $0.role, label: $0.label) }.compactMapValues { $0.count == 1 ? $0[0] : nil }
        }
        let before = singles(old)
        var isNew = false
        for (kind, e) in singles(self) {
            guard let was = before[kind] else { isNew = true; continue }
            if was.frame?.minY != e.frame?.minY || was.frame?.minX != e.frame?.minX { return false } // it came along
        }
        return isNew
    }

    public func element(_ id: ElementID) -> UIElement? {
        guard id.generation == generation else { return nil }
        return elements.first { $0.id == id }
    }

    /// The smallest element under a point, which is the one a click would reach.
    public func element(at p: Point<ScreenSpace>) -> UIElement? {
        elements.filter { $0.frame?.contains(p) == true }
            .min { ($0.frame!.size.width * $0.frame!.size.height) < ($1.frame!.size.width * $1.frame!.size.height) }
    }

    /// Where to scroll something: the middle of it, or of the part that can be seen. A page is as long as all that is on it, and its
    /// middle mostly lies below the screen. Only for scrolling: a click on something half hidden is a matter for whoever judges clicks.
    public func scrollPlace(_ e: UIElement) -> Rect<ScreenSpace>? {
        guard let whole = e.frame, !whole.size.isEmpty else { return e.frame }
        let around = [elements.first { $0.role == "Window" }?.frame, screenshot?.viewport.screen].compactMap(\.self)
        guard !around.allSatisfy({ $0.contains(whole.center) }) else { return whole }
        return around.reduce(whole) { part, area in part.intersection(area) ?? part }
    }

    public func element(for target: Target) -> UIElement? {
        switch target {
        case .element(let id): element(id)
        case .point(let p): element(at: p)
        }
    }

    /// Compact text for the model, one element per line. Everything here is untrusted screen content.
    public func outline(maxElements: Int = 400, maxTextLength: Int = 120) -> String {
        var lines = ["app: \(ScreenText.clean(app.name, limit: maxTextLength)) | window: \(ScreenText.clean(app.windowTitle, limit: maxTextLength))"]
        lines += notes.map { "note: \($0)" }
        if let url = app.url { lines.append("url: \(ScreenText.clean(url, limit: 300))") }
        lines += moved(maxTextLength)
        // A sheet has hundreds of empty cells, and what comes after them, such as every button, would fall off the end.
        var spare = elements.count - maxElements, empty: Set<Int> = []
        if spare > 0 {
            for i in elements.indices.reversed() where spare > 0 {
                let e = elements[i]
                guard ["TextField", "Cell", "StaticText"].contains(e.role), e.value?.isEmpty ?? true, !e.isFocused, !e.isSelected, !e.isSecure, !moreAbove.contains(e.id.index), !moreBelow.contains(e.id.index),
                      let parent = e.parent, elements.indices.contains(parent), ["Table", "Outline", "Grid", "Row"].contains(elements[parent].role) else { continue }
                empty.insert(i)
                spare -= 1
            }
        }
        let places = Set(elements.compactMap { e -> String? in
            switch e.entry {
            case .file(let place), .folder(let place): place
            case .sidebar, nil: nil
            }
        }), showsPlaces = places.count > 1
        // Of a chosen file the name says everything. Its row beside it only led models to drag that, or to look for its name.
        let rows = Set(elements.indices.filter { name(inRow: elements[$0]) != nil && !elements[$0].isFocused })
        // Date, size and kind stand on the line of their file: four lines for every file made a screen twice as long, and every later turn pays again.
        var facts: [Int: [Int]] = [:], told: Set<Int> = []
        for i in elements.indices {
            guard let entry = elements[i].entry, entry != .sidebar, elements[i].role == "TextField", let frame = elements[i].frame else { continue }
            for j in elements.indices.dropFirst(i + 1).prefix(8) {
                let e = elements[j]
                guard e.entry == nil, e.role == "StaticText" || e.role == "DisclosureTriangle" else { break }
                guard e.role == "StaticText" else { continue }
                guard let there = e.frame, there.minX > frame.minX, frame.minY <= there.center.y, there.center.y < frame.maxY, e.value?.isEmpty ?? true, !e.label.isEmpty, !moreAbove.contains(j), !moreBelow.contains(j) else { break }
                facts[i, default: []].append(j)
                told.insert(j)
            }
        }
        let listed = elements.indices.filter { !empty.contains($0) && !rows.contains($0) && !told.contains($0) }.prefix(maxElements)
        for e in listed.map({ elements[$0] }) {
            if moreAbove.contains(e.id.index) { lines.append("(more above here: scroll up to see it)") }
            var line = "e\(number(of: e)) \(e.role) \"\(ScreenText.clean(e.label, limit: maxTextLength))\""
            if let hint = e.hint { line += " (hint: \"\(hint)\")" }
            if e.isSecure { line += " (hidden value)" }
            else if let v = e.value, !v.isEmpty { line += " = \"\(ScreenText.clean(v, limit: maxTextLength))\"" }
            if e.isFocused { line += " focused" }
            if e.isSelected { line += " selected" }
            if !e.isEnabled { line += " disabled" }
            switch e.entry {
            case .file(let place): line += " file" + (showsPlaces ? " in \"\(ScreenText.clean(place, limit: maxTextLength))\"" : "")
            case .folder(let place): line += " folder" + (showsPlaces ? " in \"\(ScreenText.clean(place, limit: maxTextLength))\"" : "")
            case .sidebar: line += " (sidebar, not in the list)"
            case nil: break
            }
            if let more = facts[e.id.index] { line += " (" + more.map { ScreenText.clean(elements[$0].label, limit: 60) }.joined(separator: ", ") + ")" }
            lines.append(line)
            if moreBelow.contains(e.id.index) { lines.append("(more below here: scroll down to see it)") }
        }
        if !empty.isEmpty { lines.append("(\(empty.count) empty cells not listed)") }
        if listed.count + empty.count + rows.count + told.count < elements.count { lines.append("(\(elements.count - listed.count - empty.count - rows.count - told.count) more elements not listed)") }
        return lines.joined(separator: "\n")
    }
}

extension Snapshot {
    /// The file or folder a target means, by its name or by its row, which may be listed as well when it is chosen.
    public func file(at target: Target) -> UIElement? {
        guard let e = element(for: target) else { return nil }
        let name = name(inRow: e) ?? e
        guard let entry = name.entry, entry != .sidebar else { return nil }
        return name
    }

    /// The entry that a row without a name of its own stands for. Listed is only a row that is chosen.
    public func name(inRow e: UIElement) -> UIElement? {
        guard e.role == "Row", e.label.isEmpty else { return nil }
        return elements.first { $0.parent == e.id.index && $0.entry != nil && $0.role != "Image" }
    }

    /// What was moved, by where it is now.
    private func moved(_ maxTextLength: Int) -> [String] {
        func quoted(_ s: String) -> String { "\"\(ScreenText.clean(s, limit: maxTextLength))\"" }
        var places: [String?] = []
        for move in moves where !places.contains(move.now) { places.append(move.now) }
        return places.map { place in
            let here = moves.filter { $0.now == place }, names = here.prefix(100).map { ($0.isFolder ? "the folder " : "") + quoted($0.name) }.joined(separator: ", ")
            let more = here.count > 100 ? " and \(here.count - 100) more" : ""
            return "moved in this task, " + (place.map { "now in the folder \(quoted($0))" } ?? "and nobody knows where to") + ": \(names)\(more)"
        } + oddities.map { "look closely: \($0)" }
    }

    /// What is often a mistake, and may be meant. A model read a list with one .txt among the downloads, repeated it in its summary,
    /// and did not notice.
    private var oddities: [String] {
        func kind(_ name: String) -> String? {
            guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return nil }
            let kind = ScreenText.clean(name[dot...].lowercased(), limit: 12)
            return kind.dropFirst().isEmpty || !kind.dropFirst().allSatisfy { $0.isLetter || $0.isNumber } ? nil : kind
        }
        func quoted(_ names: [String]) -> String { names.prefix(20).map { "\"\(ScreenText.clean($0, limit: 80))\"" }.joined(separator: ", ") + (names.count > 20 ? " and \(names.count - 20) more" : "") }
        var out: [String] = []
        let files = Dictionary(grouping: moves.filter { !$0.isFolder }) { kind($0.name) }
        for (kind, moved) in files.sorted(by: { ($0.key ?? "") < ($1.key ?? "") }) {
            guard let kind else { continue }
            let places = Dictionary(grouping: moved) { $0.now ?? "" }
            if places.count > 1 {
                out.append("the \(kind) files are in \(places.count) different folders: " + places.sorted { $0.key < $1.key }.map { "\(quoted($0.value.map(\.name))) in \($0.key.isEmpty ? "an unknown place" : quoted([$0.key]))" }.joined(separator: "; "))
            }
            let sources = Set(moved.map(\.from)), left = elements.filter { e in
                guard case .file(let place)? = e.entry, sources.contains(place), e.role != "Row" else { return false }
                return Self.isKind(e.value ?? e.label, kind)
            }.map(\.label)
            if !left.isEmpty { out.append("some \(kind) files were moved and these were not: \(quoted(left))") }
        }
        let folders = moves.filter(\.isFolder).map(\.name)
        if !folders.isEmpty { out.append("whole folders were moved, not only files: \(quoted(folders))") }
        return out
    }
    private static func isKind(_ name: String, _ kind: String) -> Bool { name.lowercased().hasSuffix(kind) }
}

/// Cleaning for text read off the screen, which may be written by an attacker.
public enum ScreenText {
    /// Drops invisible characters used to smuggle instructions, flattens newlines so one element
    /// cannot forge another line of the outline, and shortens.
    public static func clean(_ s: String, limit: Int = .max) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            switch u.value {
            case 0x200D, 0xFE0E, 0xFE0F: out.append(u) // emoji joiners and variation selectors
            case 0x22: out.append("'")
            default:
                switch u.properties.generalCategory {
                case .format, .privateUse, .unassigned, .surrogate: continue
                case .control, .lineSeparator, .paragraphSeparator: out.append(" ")
                default: out.append(u)
                }
            }
        }
        let text = String(out).split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return text.count > limit ? text.prefix(limit) + "…" : text
    }

    /// For comparing labels with word lists: compatibility-folded, lowercase, no accents, nothing invisible.
    public static func matchKey(_ s: String) -> String {
        clean(s).precomposedStringWithCompatibilityMapping
            .replacingOccurrences(of: "\u{200D}", with: "").replacingOccurrences(of: "’", with: "'")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
