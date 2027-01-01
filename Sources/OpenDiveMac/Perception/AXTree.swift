import AppKit
import ApplicationServices
import OpenDiveCore
import Synchronization
import UniformTypeIdentifiers

/// AXUIElement is an immutable reference to an object in another process and is safe to share.
struct AXHandle: @unchecked Sendable, Hashable {
    let ref: AXUIElement
    static func == (a: Self, b: Self) -> Bool { CFEqual(a.ref, b.ref) }
    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(ref)) }
}

/// One element as it is right now, for checking a target just before acting on it.
struct LiveElement: Sendable {
    var handle: AXHandle, processID: pid_t
    /// The same words as in `UIElement`.
    var role: String, subrole: String, label: String
    var frame: Rect<ScreenSpace>?
    var isEnabled: Bool, isSecure: Bool
}

/// Reads accessibility trees. Every question is a round trip answered by the other app's main thread, so
/// the number of questions decides the speed.
enum AXTree {
    /// `name` is the title or description, without what an empty field shows.
    struct SecureField: Sendable { var handle: AXHandle, frame: Rect<ScreenSpace>?, name: String }

    /// Fields that have held a password. "Show password" makes an ordinary field of one, or puts an ordinary
    /// one in its place, and it is still a password.
    struct Secrets: Sendable {
        var handles: Set<AXHandle> = [], places: [SecureField] = []

        func contains(_ handle: AXHandle, at frame: Rect<ScreenSpace>?, named name: String) -> Bool {
            handles.contains(handle) || places.contains { place in
                guard let a = place.frame, let b = frame, a.isClose(to: b) else { return false }
                return name == place.name
            }
        }
    }

    struct Tree: Sendable {
        var elements: [UIElement] = []
        /// By `ElementID.index`.
        var handles: [AXHandle] = []
        /// Every password field met, listed or not.
        var secure: [SecureField] = []
        var url: String?
        /// The address of every page, without the ones that are embedded in another.
        var pages: [String] = []
        var hasWebContent = false
        /// Where a list or page goes on beyond what is listed, as in `Snapshot`.
        var moreAbove: Set<Int> = [], moreBelow: Set<Int> = []
        /// Something exists that is not listed because it cannot be seen.
        var hasHidden = false
        /// The whole visible tree was read, so no password field can have been missed.
        var isComplete = true
        /// What was not answered, for tests and for finding faults: "limit", "walk", "fields" or "details".
        var gaps: [String] = []
        /// When the last answer came in about something that can be seen.
        var readAt = Moment.now
    }

    /// What to look for. `passwords` only finds secure fields, at half the cost.
    ///
    /// With `forPicture`, what cannot be seen is asked last, while the caller waits for a picture anyway.
    /// That is one more round trip per control, so without a picture everything is asked at once.
    enum Purpose: Sendable { case elements(generation: Int, forPicture: Bool = false), passwords }

    private static let fields: Set<String> = ["TextField", "TextArea", "ComboBox", "SearchField"]
    private static let valued: Set<String> = ["CheckBox", "PopUpButton", "Slider", "Incrementor", "Switch"]
    /// One of several, such as a tab.
    private static let choices: Set<String> = ["RadioButton", "MenuItem", "MenuBarItem"]
    private static let structural: Set<String> = [
        "Application", "Group", "ScrollArea", "SplitGroup", "Unknown", "LayoutArea", "LayoutItem", "Window", "ScrollBar", "ValueIndicator", "Splitter", "List", "Row",
        "Cell", "Column", "Table", "Outline", "WebArea", "Menu", "MenuBar",
    ]
    private static let passive: Set<String> = ["Image", "Unknown", "Group", "LayoutArea", "LayoutItem", "ScrollArea", "SplitGroup", "Window", "WebArea", "Application", "Canvas"]
    /// Drawn in a window of their own, so the window they belong to does not cut them off.
    private static let floating: Set<String> = ["Window", "Menu", "Sheet", "Popover", "Drawer"]
    private static let clipping: Set<String> = ["ScrollArea", "Window"]
    /// Their parts are of no use to anyone.
    private static let leaves: Set<String> = ["Slider", "ScrollBar"]
    /// Know which of their items are chosen, which saves asking every item.
    private static let choosing: Set<String> = ["Table", "Outline", "List", "Browser", "Grid"]

    // MARK: Whole trees

    private struct Visit {
        var handle: AXHandle, parent: Int? = nil
        var clip: Rect<ScreenSpace>? = nil
        /// Windows in front of the one this element is drawn in.
        var covers: [Rect<ScreenSpace>]
        /// The scroll area around it, and whether it is part of a web page.
        var area: Int? = nil, isInPage = false
        /// Of a Finder window.
        var isInSidebar = false
    }
    private struct Node {
        var item: Item, handle: AXHandle, children: [Int] = [], isListed: Bool, isDefault = false
        /// For a scroll area: the one around it, and whether something was left out above or below.
        var area: Int? = nil, isCutAbove = false, isCutBelow = false
        /// Belongs to the sidebar of a Finder window.
        var isInSidebar = false
        var isInPage = false
        /// Many pages keep a link or two above their top, for keyboards. Nobody can scroll to those.
        var hasOnlyLinksAbove = true
    }

    /// Reads everything visible below `roots`, a level at a time. `windows` is the front to back list.
    static func read(_ roots: [AXUIElement], focused: AXUIElement? = nil, for purpose: Purpose, windows: [ScreenWindow], displays: [Rect<ScreenSpace>],
                     secrets: Secrets = Secrets(), limit: Int = 1500, budget: UInt64 = 400) throws -> Tree {
        var tree = Tree(), nodes: [Node] = [], seen: Set<AXHandle> = [], picked: Set<AXHandle> = []
        let deadline = Moment.now + budget
        var pid: pid_t = 0, isFinderWindow = false
        if let root = roots.first { AXUIElementGetPid(root, &pid) }
        let isFinder = Finder.isRunning(as: pid)
        var level = roots.map { Visit(handle: AXHandle(ref: $0), covers: []) }
        seen.formUnion(level.map(\.handle))
        while !level.isEmpty {
            try Task.checkCancellation()
            if nodes.count + level.count > limit { level.removeLast(nodes.count + level.count - limit); tree.isComplete = false; tree.gaps.append("limit") }
            let items = fetch(level.map(\.handle), for: purpose, secrets, isFinder: isFinder, before: deadline)
            tree.readAt = .now
            var next: [Visit] = []
            for (visit, answer) in zip(level, items) {
                guard case .item(let item) = answer else {
                    if case .noAnswer = answer { tree.isComplete = false; tree.gaps.append("walk") }
                    continue
                }
                if item.isSecure { tree.secure.append(SecureField(handle: visit.handle, frame: item.frame, name: item.name)) }
                var clip = visit.clip, covers = visit.covers
                if floating.contains(item.role) || visit.parent == nil, let frame = item.frame {
                    // Find the real window, to know what lies in front of it.
                    clip = nil
                    covers = windows.firstIndex { $0.processID == pid && $0.frame.isClose(to: frame) }.map { windows[..<$0].filter(\.hidesWhatIsBehind).map(\.frame) } ?? []
                }
                let isVisible: Bool
                if let frame = item.frame, !frame.size.isEmpty {
                    let isWhole = covers.isEmpty && displays.contains { $0.contains(frame) } && clip?.contains(frame) ?? true
                    let parts = isWhole ? [frame] : displays.compactMap { display in frame.intersection(display).flatMap { p in clip.map { p.intersection($0) } ?? p } }
                    // Browsers squeeze what is outside the page's visible part into a sliver at its edge.
                    let least = item.role == "StaticText" ? 4.0 : 2 // no letter is lower than that
                    let isGone = { (part: Rect<ScreenSpace>) in part.size.height < least || part.size.width < 2 || covers.contains { $0.contains(part) } }
                    guard !parts.allSatisfy(isGone) else {
                        tree.hasHidden = true
                        if let area = visit.area { cut(&nodes, at: area, by: item.role, frame) }
                        continue
                    }
                    isVisible = true
                } else {
                    // A closed menu has no size. Its items would only be noise.
                    if item.role == "Menu" { continue }
                    isVisible = item.frame == nil
                }
                let me = nodes.count
                if item.role == "Window", item.identifier == "FinderWindow" { isFinderWindow = true }
                if item.role == "WebArea" {
                    if tree.url == nil { tree.url = item.url }
                    if let url = item.url, !visit.isInPage { tree.pages.append(url) }
                    if !item.children.isEmpty { tree.hasWebContent = true }
                    // A page can place a field outside the element that contains it, where the walk would not look.
                    let found = passwords(inPage: visit.handle.ref, secrets)
                    tree.secure += found.fields
                    if !found.isComplete { tree.isComplete = false; tree.gaps.append("fields") }
                }
                if choosing.contains(item.role), let sets = attributes(visit.handle.ref, chosen) {
                    picked.formUnion(sets.flatMap { $0 as? [AXUIElement] ?? [] }.map(AXHandle.init))
                }
                let isFocused = focused.map { CFEqual($0, visit.handle.ref) } ?? false
                // The policy judges a button by the page or the question around it, named or not.
                let isPlace = item.role == "WebArea" || item.subrole.hasSuffix("Dialog")
                let isNamed = !item.label.isEmpty || isPlace || !(structural.contains(item.role) || item.role == "MenuItem" || item.role == "StaticText")
                // Finder's window has two lists. The files are in the one that it calls ListView in every language.
                let isInSidebar = visit.isInSidebar || item.role == "Outline" && isFinderWindow && item.identifier != "ListView"
                nodes.append(Node(item: item, handle: visit.handle, isListed: isVisible && (isNamed || isFocused), area: visit.area, isInSidebar: isInSidebar, isInPage: visit.isInPage))
                nodes[me].item.isFocused = isFocused
                if let parent = visit.parent { nodes[parent].children.append(me) }
                if clipping.contains(item.role), let frame = item.frame, !frame.size.isEmpty { clip = clip?.intersection(frame) ?? frame }
                let area = item.role == "ScrollArea" ? me : floating.contains(item.role) ? nil : visit.area
                if let area {
                    if item.goesOnAbove { (nodes[area].isCutAbove, nodes[area].hasOnlyLinksAbove) = (true, false) }
                    if item.goesOnBelow { nodes[area].isCutBelow = true }
                }
                // Trees can contain themselves. A password field's children may spell out its contents.
                guard !item.isSecure, !leaves.contains(item.role) else { continue }
                next += item.children.map(AXHandle.init).filter { seen.insert($0).inserted }
                    .map { Visit(handle: $0, parent: me, clip: clip, covers: covers, area: area, isInPage: visit.isInPage || item.role == "WebArea", isInSidebar: isInSidebar) }
            }
            level = next
        }
        guard case .elements(let generation, _) = purpose else { return tree }
        for i in nodes.indices where picked.contains(nodes[i].handle) {
            nodes[i].item.isSelected = true
            nodes[i].isListed = true
        }
        if isFinder { nameRows(&nodes) }
        if tree.hasWebContent { hideScrolledOut(&nodes, processID: pid, before: deadline) }
        // An entry that takes the place of another while ⌥ is held lies exactly on it, and a click there reaches the other one.
        for i in nodes.indices where nodes[i].item.role == "Menu" {
            var taken: Set<Rect<ScreenSpace>> = []
            for child in nodes[i].children where nodes[child].item.role == "MenuItem" {
                if let frame = nodes[child].item.frame, !frame.size.isEmpty, !taken.insert(frame).inserted { nodes[child].isListed = false }
            }
        }
        // Not visible in a picture, so whoever compares this with one can already do so while these are asked.
        let controls = nodes.indices.filter { nodes[$0].isListed && !nodes[$0].item.isDescribed && nodes[$0].item.role != "StaticText" && !structural.contains(nodes[$0].item.role) }
        for (i, details) in zip(controls, ask(controls.map { nodes[$0].handle }, before: deadline, details)) {
            guard let details else { tree.isComplete = false; tree.gaps.append("details"); continue }
            describe(&nodes[i].item, details)
        }
        // What has neither a name nor a help text may still say in the page's code what it is.
        let signs = nodes.indices.filter { nodes[$0].isInPage && nodes[$0].isListed && pressed.contains(nodes[$0].item.role) && nodes[$0].item.label.isEmpty && nodes[$0].item.hints.allSatisfy(\.isEmpty) }
        for (i, hint) in zip(signs, ask(signs.map { nodes[$0].handle }, before: deadline, webHint)) {
            if let hint, !hint.isEmpty { nodes[i].item.hints.append(hint) }
        }
        for i in nodes.indices where nodes[i].item.role == "Window" || nodes[i].item.role == "Sheet" {
            guard let button = element(nodes[i].handle.ref, "AXDefaultButton"), let hit = nodes.firstIndex(where: { CFEqual($0.handle.ref, button) }) else { continue }
            nodes[hit].isDefault = true
        }
        for i in nodes.indices where nodes[i].isCutAbove || nodes[i].isCutBelow {
            // The scroll bar knows best. Chromium's pages have none.
            guard let bar = element(nodes[i].handle.ref, "AXVerticalScrollBar"), let place = copy(bar, "AXValue") as? Double else {
                if nodes[i].hasOnlyLinksAbove { nodes[i].isCutAbove = false }
                continue
            }
            if place <= 0.001 { nodes[i].isCutAbove = false }
            if place >= 0.999 { nodes[i].isCutBelow = false }
        }
        list(nodes, roots: roots.count, generation: generation, into: &tree)
        return tree
    }

    /// Finder chooses rows and groups, and only what is in them has a name, so that is marked as chosen too. The row stays, for the
    /// policy: it holds the kind and the size as well. It gets no name, because it has none when it is looked at again.
    private static func nameRows(_ nodes: inout [Node]) {
        for i in nodes.indices where nodes[i].isInSidebar && nodes[i].item.entry == nil && !structural.contains(nodes[i].item.role) { nodes[i].item.entry = .sidebar }
        // The small picture before every name. Without a name of its own a model took it for a box to tick, and those in the sidebar are called
        // "clock" or "document", which says less than the name beside them.
        for i in nodes.indices where nodes[i].item.role == "Image" && (nodes[i].item.label.isEmpty || nodes[i].isInSidebar) { nodes[i].isListed = false }
        for i in nodes.indices where nodes[i].item.isSelected && nodes[i].item.label.isEmpty {
            var open = nodes[i].children, name: Int?
            while name == nil, !open.isEmpty {
                name = open.first { nodes[$0].item.entry != nil && nodes[$0].item.role != "Image" || nodes[$0].item.isFile }
                open = open.flatMap { nodes[$0].children }
            }
            if let name, nodes[i].item.role != "Cell" {
                nodes[name].item.isSelected = true
                if nodes[i].item.role != "Row" { nodes[i].isListed = false }
            } else if nodes[i].item.role == "Cell" { nodes[i].isListed = false }
        }
    }

    /// A list that scrolls inside a page still names all of its entries, at places where something else is drawn: "City 1" lay over the
    /// field above the list, and a model aims there. No attribute tells such a box from one that lets its contents stand out, as a menu
    /// does. So where something lies outside a box around it, the page is asked what is really at a few of these places.
    private static func hideScrolledOut(_ nodes: inout [Node], processID: pid_t, before deadline: Moment) {
        var parents = [Int?](repeating: nil, count: nodes.count)
        for i in nodes.indices { for child in nodes[i].children { parents[child] = i } }
        // By its middle, because that is where a click or a scroll goes.
        func isOutside(_ a: Rect<ScreenSpace>, _ box: Rect<ScreenSpace>) -> Bool { a.center.y <= box.minY + 1 || a.center.y >= box.maxY - 1 }
        // For every box, what lies above or below it.
        var outside: [Int: [Int]] = [:]
        for i in nodes.indices where nodes[i].isInPage && nodes[i].isListed {
            guard let frame = nodes[i].item.frame, !frame.size.isEmpty else { continue }
            var up = parents[i]
            while let box = up, nodes[box].isInPage {
                if let around = nodes[box].item.frame, !around.size.isEmpty, isOutside(frame, around) { outside[box, default: []].append(i) }
                up = parents[box]
            }
        }
        let app = AXUIElementCreateApplication(processID)
        func isReallyThere(_ i: Int) -> Bool {
            guard let place = nodes[i].item.frame?.center else { return true }
            var hit: AXUIElement?
            // Chromium answers the first question about a place from memory, and looks only then.
            _ = AXUIElementCopyElementAtPosition(app, Float(place.x), Float(place.y), &hit)
            guard AXUIElementCopyElementAtPosition(app, Float(place.x), Float(place.y), &hit) == .success, let hit else { return true }
            return CFEqual(hit, nodes[i].handle.ref) || hit.isInside(nodes[i].handle.ref)
        }
        var asked = 0
        for box in outside.keys.sorted() {
            let all = outside[box]?.filter { nodes[$0].isListed } ?? []
            guard !all.isEmpty else { continue }
            guard asked < 40, Moment.now < deadline else { return } // too much is better than too little
            let samples = Set([all[0], all[all.count / 2], all[all.count - 1]])
            asked += samples.count
            guard let around = nodes[box].item.frame, !samples.contains(where: isReallyThere) else { continue }
            for i in all where !nodes[i].item.isFocused {
                nodes[i].isListed = false
                if let frame = nodes[i].item.frame, frame.center.y <= around.minY + 1 { (nodes[box].isCutAbove, nodes[box].hasOnlyLinksAbove) = (true, false) } else { nodes[box].isCutBelow = true }
            }
        }
    }

    /// Notes on which side of the scroll area something was left out. Browsers squeeze what is outside into a sliver at the edge.
    private static func cut(_ nodes: inout [Node], at area: Int, by role: String, _ frame: Rect<ScreenSpace>) {
        var next: Int? = area
        while let i = next {
            if let view = nodes[i].item.frame, !view.size.isEmpty {
                if frame.maxY <= view.minY + 3 {
                    nodes[i].isCutAbove = true
                    if role != "Link" { nodes[i].hasOnlyLinksAbove = false }
                    return
                }
                if frame.minY >= view.maxY - 3 { nodes[i].isCutBelow = true; return }
            }
            next = nodes[i].area
        }
    }

    /// Asks the browser for its text fields instead of looking for them. Both engines answer this for VoiceOver.
    /// Complete unless some answer is missing.
    static func passwords(inPage area: AXUIElement, _ secrets: Secrets = Secrets()) -> (fields: [SecureField], isComplete: Bool) {
        let most = 200, query: [String: Any] = ["AXSearchKey": "AXTextFieldSearchKey", "AXDirection": "AXDirectionNext", "AXResultsLimit": most, "AXVisibleOnly": false]
        var found: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(area, "AXUIElementsForSearchPredicate" as CFString, query as CFDictionary, &found)
        let handles = (found as? [AXUIElement] ?? []).map(AXHandle.init)
        var fields: [SecureField] = [], isComplete = error != .cannotComplete && handles.count < most
        for (handle, answer) in zip(handles, fetch(handles, for: .passwords, secrets, before: Moment.now + 100)) {
            switch answer {
            case .item(let item): if item.isSecure { fields.append(SecureField(handle: handle, frame: item.frame, name: item.name)) }
            case .gone: break
            case .noAnswer: isComplete = false
            }
        }
        return (fields, isComplete)
    }

    /// Lists nodes in reading order, although they were read level by level.
    private static func list(_ nodes: [Node], roots: Int, generation: Int, into tree: inout Tree) {
        var isChild = Set<Int>()
        for node in nodes { isChild.formUnion(node.children) }
        /// By node, for those that are listed.
        var numbers = [Int?](repeating: nil, count: nodes.count)
        var stack: [(node: Int, parent: Int?)] = nodes.indices.filter { !isChild.contains($0) }.reversed().map { ($0, nil) }
        while let (i, parent) = stack.popLast() {
            let node = nodes[i], item = node.item
            var me = parent
            if node.isListed {
                me = tree.elements.count
                numbers[i] = me
                tree.elements.append(UIElement(id: ElementID(generation: generation, index: tree.elements.count), parent: parent, role: item.role, subrole: item.subrole,
                                               label: item.label, hints: item.hints.filter { !$0.isEmpty && $0 != item.label }, value: item.value, frame: item.frame, isEnabled: item.isEnabled,
                                               isFocused: item.isFocused, isSecure: item.isSecure, isDefault: node.isDefault, isSelected: item.isSelected, entry: item.entry))
                tree.handles.append(node.handle)
            }
            stack += node.children.reversed().map { ($0, me) }
        }
        for i in nodes.indices where nodes[i].isCutAbove || nodes[i].isCutBelow {
            var inside: [Int] = [], open = nodes[i].children
            while let child = open.popLast() {
                // The page around it, and the head of a table, stay where they are.
                if let number = numbers[child], nodes[child].item.role != "WebArea", nodes[child].item.subrole != "SortButton" { inside.append(number) }
                open += nodes[child].children
            }
            if nodes[i].isCutAbove, let first = inside.min() { tree.moreAbove.insert(first) }
            if nodes[i].isCutBelow, let last = inside.max() { tree.moreBelow.insert(last) }
        }
    }

    // MARK: One element

    static func live(_ e: AXUIElement) -> LiveElement? {
        var pid: pid_t = 0
        AXUIElementGetPid(e, &pid)
        guard case .item(var item) = fetch(e, for: .elements(generation: 0), isFinder: Finder.isRunning(as: pid)) else { return nil }
        if !item.isDescribed, let details = details(e) { describe(&item, details) }
        return LiveElement(handle: AXHandle(ref: e), processID: pid, role: item.role, subrole: item.subrole, label: item.label, frame: item.frame,
                           isEnabled: item.isEnabled, isSecure: item.isSecure)
    }

    /// What a click there would reach, in whichever app but ours, which may not be asked (`OwnWindows`).
    static func live(at p: Point<ScreenSpace>) -> LiveElement? {
        guard !OwnWindows.shared.contain(CGPoint(x: p.x, y: p.y)) else { return nil }
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &hit) == .success else { return nil }
        return hit.flatMap(live)
    }

    static func frame(of e: AXUIElement) -> Rect<ScreenSpace>? {
        guard let v = attributes(e, place) else { return nil }
        return rect(v[0], v[1])
    }

    static func copy(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    static func firstRead<S: Sequence, Value>(_ candidates: S, _ read: (S.Element) -> Value?) -> Value? {
        for candidate in candidates {
            if let answer = read(candidate) { return answer }
        }
        return nil
    }

    /// The first answer from an element or what is in it, a few levels down.
    static func first(_ name: String, in e: AXUIElement) -> CFTypeRef? {
        var level = [e]
        for _ in 0..<4 {
            if let hit = firstRead(level, { copy($0, name) }) { return hit }
            level = level.flatMap { copy($0, "AXChildren") as? [AXUIElement] ?? [] }
        }
        return nil
    }

    static func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = copy(e, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    // MARK: Round trips

    private struct Item {
        var role: String, subrole = "", label = "", hints: [String] = [], value: String? = nil, url: String? = nil
        var frame: Rect<ScreenSpace>?
        var isEnabled = true, isFocused = false, isSecure = false, isSelected = false
        /// Help, identifier and whether it is enabled are known.
        var isDescribed = false
        var name = ""
        var children: [AXUIElement] = []
        /// A long table that only gave its visible rows.
        var goesOnAbove = false, goesOnBelow = false
        /// Only asked of Finder.
        var identifier = "", entry: FileEntry?
        var isFile: Bool { entry != nil && entry != .sidebar }
    }
    /// `gone` answers with an error at once. `noAnswer` means the app is busy, and asking on would only wait.
    private enum Answer { case item(Item), gone, noAnswer }

    /// The other app answers one question at a time, but having the next one waiting for it saves a third.
    private static let workers = 3

    private static func fetch(_ handles: [AXHandle], for purpose: Purpose, _ secrets: Secrets, isFinder: Bool = false, before deadline: Moment) -> [Answer] {
        ask(handles, before: deadline) { e in
            let answer = fetch(e, for: purpose, secrets, isFinder: isFinder)
            if case .noAnswer = answer { return nil }
            return answer
        }.map { $0 ?? .noAnswer }
    }

    /// Asks the same of many elements. Nil where no answer came, and then the rest is not asked either.
    private static func ask<T>(_ handles: [AXHandle], before deadline: Moment, _ question: @Sendable (AXUIElement) -> T?) -> [T?] {
        var answers = [T?](repeating: nil, count: handles.count)
        answers.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let slots = buffer // each index is written by one worker
            DispatchQueue.concurrentPerform(iterations: min(workers, handles.count)) { worker in
                for i in stride(from: worker, to: handles.count, by: workers) where Moment.now < deadline {
                    guard let answer = question(handles[i].ref) else { return }
                    slots[i] = answer
                }
            }
        }
        return answers
    }

    /// Attribute lists, made once. Making them for every element took as long as asking.
    private struct Names: @unchecked Sendable { // never changed after it is made
        let list: CFArray, count: Int
        init(_ names: String...) { self.init(names) }
        init(_ names: [String]) { list = names as CFArray; count = names.count }
    }
    private static let basics = Names("AXRole", "AXSubrole", "AXFrame", "AXChildren", "AXTitle", "AXDescription")
    private static let finderBasics = Names("AXRole", "AXSubrole", "AXFrame", "AXChildren", "AXTitle", "AXDescription", "AXURL", "AXFilename", "AXIdentifier")
    private static let control = Names("AXEnabled", "AXHelp", "AXIdentifier")
    private static let choice = Questions("AXSelected", "AXValue")
    private static let valuedControl = Questions("AXTitleUIElement", "AXValue")
    private static let field = Questions("AXTitleUIElement", "AXPlaceholderValue", "AXValue")
    /// The value of a secure field is never even requested.
    private static let secureField = Questions("AXTitleUIElement", "AXPlaceholderValue")
    /// What can be seen of a control, alone or together with what cannot.
    private struct Questions {
        let visible: Names, all: Names
        init(_ names: String...) { visible = Names(names); all = Names(names + ["AXEnabled", "AXHelp", "AXIdentifier"]) }
    }
    private static let chosen = Names("AXSelectedRows", "AXSelectedChildren", "AXSelectedCells")
    private static let place = Names("AXPosition", "AXSize")

    private static func fetch(_ e: AXUIElement, for purpose: Purpose, _ secrets: Secrets = Secrets(), isFinder: Bool = false) -> Answer {
        var error = AXError.success
        guard let v = attributes(e, isFinder ? finderBasics : basics, &error) else { return error == .cannotComplete ? .noAnswer : .gone }
        var item = Item(role: name(v[0]) ?? "Unknown")
        item.subrole = name(v[1]) ?? ""
        // An app that fails to say whether a field is secure is treated as if it were.
        item.isSecure = item.subrole == "SecureTextField" || (item.role == "TextField" && isFailure(v[1]))
        item.frame = rect(v[2]) ?? frame(of: e)
        item.children = v[3] as? [AXUIElement] ?? []
        if item.children.count > 50, choosing.contains(item.role),
           let rows = ["AXVisibleRows", "AXVisibleChildren"].lazy.compactMap({ copy(e, $0) as? [AXUIElement] }).first(where: { !$0.isEmpty }) {
            // Rows come first among the children, then columns. How many there are is one question for the whole table.
            var count: CFIndex = 0
            if AXUIElementGetAttributeValueCount(e, "AXRows" as CFString, &count) == .success, count > 0, count <= item.children.count {
                item.goesOnAbove = !CFEqual(rows[0], item.children[0])
                item.goesOnBelow = !CFEqual(rows[rows.count - 1], item.children[count - 1])
            }
            item.children = rows + (element(e, "AXHeader").map { [$0] } ?? [])
        }
        let title = v[4] as? String ?? "", description = v[5] as? String ?? ""
        item.name = title.isEmpty ? description : title
        item.label = item.name
        if fields.contains(item.role), secrets.contains(AXHandle(ref: e), at: item.frame, named: item.name) { item.isSecure = true }
        if item.role == "WebArea" { item.url = (copy(e, "AXURL") as? URL)?.absoluteString }
        guard !purpose.isPasswords else { return .item(item) }

        switch item.role {
        case "StaticText":
            let words = text(copy(e, "AXValue"))
            if item.label.isEmpty { item.label = words ?? "" } else { item.value = words }
        case let role where structural.contains(role): break
        default:
            let isField = fields.contains(item.role), isChoice = choices.contains(item.role)
            guard isField || isChoice || valued.contains(item.role) else { break }
            let questions = item.isSecure ? secureField : isField ? field : isChoice ? choice : valuedControl, isAll = !purpose.isForPicture
            guard let more = attributes(e, isAll ? questions.all : questions.visible, &error) else {
                return error == .cannotComplete ? .noAnswer : .gone
            }
            if !item.isSecure { item.value = text(more[questions.visible.count - 1]) }
            if isChoice { item.isSelected = more[0] as? Bool ?? false || (item.subrole == "TabButton" && item.value == "1") }
            if item.label.isEmpty, isField { item.label = more[1] as? String ?? "" }
            if item.label.isEmpty, CFGetTypeID(more[0]) == AXUIElementGetTypeID() { item.label = text(copy(more[0] as! AXUIElement, "AXValue")) ?? "" }
            if isAll { describe(&item, Array(more.suffix(3))) }
        }
        item.hints = [title, description] + item.hints
        if isFinder {
            item.identifier = v[8] as? String ?? ""
            if let url = v[6] as? URL, url.isFileURL, let shown = v[7] as? String { name(&item, shown, url) } else if item.role == "TextField", item.label.isEmpty, let shown = item.value, !shown.isEmpty, let url = Finder.addressByNeighbours(of: e, named: shown) {
                name(&item, shown, url)
            }
        }
        return .item(item)
    }

    /// A file in Finder. A list calls it a field without a name and with the name as its value.
    private static func name(_ item: inout Item, _ shown: String, _ url: URL) {
        let real = url.lastPathComponent
        item.label = shown
        // "Report" may be Report.app, and who decides about it should know.
        item.value = real == shown ? nil : real
        item.entry = Finder.entry(url)
    }

    /// Nil only when the app does not answer.
    private static func details(_ e: AXUIElement) -> [AnyObject]? {
        var error = AXError.success
        let answer = attributes(e, control, &error)
        return answer ?? (error == .cannotComplete ? nil : [])
    }

    /// Takes the answer to `control`.
    private static func describe(_ item: inout Item, _ details: [AnyObject]) {
        // What is no control may call itself disabled and mean something else: every icon in Finder is an image view that
        // cannot be edited, and a chart in a sheet says it as well.
        item.isEnabled = passive.contains(item.role) || details.first as? Bool ?? true
        item.hints += details.dropFirst().compactMap { $0 as? String }
        item.isDescribed = true
    }

    private static let pressed: Set<String> = ["Button", "Link", "MenuButton", "PopUpButton", "CheckBox", "RadioButton", "Switch"]
    private static let web = Names("AXDOMClassList", "AXDOMIdentifier", "AXURL")
    /// Empty when there is nothing to say. What is inside a button, such as its picture, browsers do not tell.
    private static func webHint(_ e: AXUIElement) -> String? {
        guard let v = attributes(e, web) else { return "" }
        return WebHint.words(names: (v[0] as? [String] ?? []) + [v[1] as? String].compactMap(\.self), addresses: [v[2] as? URL].compactMap(\.self)) ?? ""
    }

    private static func attributes(_ e: AXUIElement, _ names: Names, _ error: inout AXError) -> [AnyObject]? {
        var raw: CFArray?
        error = AXUIElementCopyMultipleAttributeValues(e, names.list, [], &raw)
        guard error == .success, let v = raw as? [AnyObject], v.count == names.count else { return nil }
        return v
    }

    private static func attributes(_ e: AXUIElement, _ names: Names) -> [AnyObject]? {
        var error = AXError.success
        return attributes(e, names, &error)
    }

    /// In a batch, a missing attribute arrives as an error wrapped in a value.
    private static func isFailure(_ v: AnyObject) -> Bool {
        var error = AXError.success
        guard CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetValue(v as! AXValue, .axError, &error) else { return false }
        return error != .noValue && error != .attributeUnsupported
    }

    private static func text(_ v: AnyObject?) -> String? {
        switch v {
        case let s as String: s
        case let s as NSAttributedString: s.string
        case let n as NSNumber: n.stringValue
        default: nil
        }
    }

    /// "AXButton" is "Button" everywhere else.
    private static func name(_ v: AnyObject) -> String? { (v as? String).map { $0.hasPrefix("AX") ? String($0.dropFirst(2)) : $0 } }

    private static func rect(_ v: AnyObject) -> Rect<ScreenSpace>? {
        var r = CGRect.zero
        guard CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetValue(v as! AXValue, .cgRect, &r) else { return nil }
        return Rect(r)
    }

    private static func rect(_ position: AnyObject, _ size: AnyObject) -> Rect<ScreenSpace>? {
        var p = CGPoint.zero, s = CGSize.zero
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID(),
              AXValueGetValue(position as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s) else { return nil }
        return Rect(CGRect(origin: p, size: s))
    }
}

extension AXTree.Purpose {
    fileprivate var isPasswords: Bool { if case .passwords = self { true } else { false } }
    fileprivate var isForPicture: Bool { if case .elements(_, true) = self { true } else { false } }
}

/// What only Finder has.
enum Finder {
    static let bundleID = "com.apple.finder"
    private static let known = Mutex<[pid_t: Bool]>([:])

    static func isRunning(as pid: pid_t) -> Bool {
        if let answer = known.withLock({ $0[pid] }) { return answer }
        // Not kept for an app that is not registered yet.
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        let answer = app.bundleIdentifier == bundleID
        known.withLock { if $0.count > 200 { $0 = [:] }; $0[pid] = answer }
        return answer
    }

    /// Where the file behind an element is.
    static func address(of e: AXUIElement) -> URL? {
        if let url = AXTree.copy(e, "AXURL") as? URL { return url }
        guard AXTree.copy(e, "AXRole") as? String == "AXTextField", let name = AXTree.copy(e, "AXValue") as? String, !name.isEmpty else { return nil }
        return addressByNeighbours(of: e, named: name)
    }

    /// Now and then a row in a list has lost its address, for many seconds, while its name is there (seen after folders were made; why is
    /// not known). The others in the list say which folder it is in, if they agree, and the disk has to know the file.
    static func addressByNeighbours(of e: AXUIElement, named name: String) -> URL? {
        guard !name.contains("/"), let cell = AXTree.element(e, "AXParent"), ["AXCell", "AXGroup"].contains(AXTree.copy(cell, "AXRole") as? String),
              let list = e.ancestors.first(where: { ["AXOutline", "AXList"].contains(AXTree.copy($0, "AXRole") as? String) }) else { return nil }
        let rows = AXTree.firstRead(["AXVisibleRows", "AXVisibleChildren"]) { AXTree.copy(list, $0) as? [AXUIElement] } ?? []
        let folders = Set(rows.prefix(60).compactMap { AXTree.first("AXURL", in: $0) as? URL }.map { $0.deletingLastPathComponent() })
        guard folders.count == 1, let folder = folders.first else { return nil }
        var info = stat()
        let path = folder.appending(path: name).path
        guard lstat(path, &info) == 0 else { return nil }
        return URL(filePath: path, directoryHint: info.st_mode & S_IFMT == S_IFDIR ? .isDirectory : .notDirectory)
    }

    /// From the address alone: a look at the disk could make macOS ask the person. An app is a folder too, but nobody files things in one.
    static func entry(_ url: URL) -> FileEntry {
        let place = url.deletingLastPathComponent().lastPathComponent
        let isPackage = !url.pathExtension.isEmpty && UTType(filenameExtension: url.pathExtension, conformingTo: .directory)?.conforms(to: .package) ?? false
        return url.hasDirectoryPath && !isPackage ? .folder(in: place) : .file(in: place)
    }
}
