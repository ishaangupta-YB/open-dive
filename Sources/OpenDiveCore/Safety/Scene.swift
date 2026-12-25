import Foundation

/// One snapshot as the policy reads it: what kind of place it is, and how its elements relate.
///
/// Made for one question and thrown away. What takes long is worked out when first needed.
final class Scene {
    let snapshot: Snapshot
    let task: TaskContext
    let apps: Set<Places.Kind>
    let address: WebAddress?
    let pages: Set<Places.Page>
    let isBrowser: Bool
    /// The browser gives an address that cannot be judged: malformed, or a page made up by another one.
    var isAddressUnreadable: Bool { snapshot.app.url?.isEmpty == false && address.map { !$0.isWeb && !$0.isBrowserInternal } ?? true }
    private(set) lazy var user = UserWords(task.userText)
    /// A browser's full-page warning that a site is not who it claims to be.
    private(set) lazy var isWarning = isBrowser && Self.senses(snapshot.app.windowTitle).contains(.warning)
    /// Every text field with what it is for.
    private(set) lazy var fields: [(element: UIElement, senses: Senses)] = snapshot.elements.lazy.filter(Self.isInput).map { ($0, Self.fieldSenses($0)) }
    /// Everything else somebody has set: pop-ups, boxes, sliders.
    private(set) lazy var choices: [UIElement] = snapshot.elements.filter { e in
        switch e.role {
        case "PopUpButton", "MenuButton", "CheckBox", "RadioButton", "Switch", "Slider", "Incrementor", "DateTimeArea", "DateField", "TimeField", "ColorWell", "ListBox":
            e.value?.isEmpty == false && !e.subrole.hasSuffix("TabButton")
        default: false
        }
    }
    private(set) lazy var secureFields: [Int] = snapshot.elements.indices.filter { snapshot.elements[$0].isSecure }
    private lazy var dialogs: [UIElement] = snapshot.elements.filter(Self.isDialog)
    private(set) lazy var hasCardFields = fields.contains { $0.senses.contains(.card) }
    /// Addresses in recipient fields that the person never mentioned.
    private(set) lazy var strangers = fields.filter { !$0.senses.isDisjoint(with: [.recipient, .cc, .bcc, .payee]) }
        .flatMap { UserWords.emails(in: $0.element.value ?? "") }.filter { !user.contain($0) }
    private var captchas: [Int: Bool] = [:]
    private lazy var hasWebArea = isBrowser && snapshot.elements.contains { $0.role == "WebArea" }

    init(_ snapshot: Snapshot, _ task: TaskContext) {
        self.snapshot = snapshot
        self.task = task
        apps = Places.kinds(ofApp: snapshot.app.bundleID)
        address = snapshot.app.url.flatMap(WebAddress.init)
        pages = address.map(Places.kinds(of:)) ?? []
        isBrowser = apps.contains(.browser) || snapshot.app.url?.isEmpty == false
    }

    var isStrict: Bool { task.trust == .strict }
    var isChat: Bool { apps.contains(.chat) || pages.contains(.chat) }
    var isMail: Bool { apps.contains(.mail) || pages.contains(.mail) }
    var takesFiles: Bool { isBrowser || isMail || isChat }
    var isCode: Bool { apps.contains(.shell) || apps.contains(.editor) || pages.contains(.shell) || isDeveloperTools || isUnknownTerminal }

    /// Undocked browser developer tools: "DevTools - example.com", "Web Inspector — …", "Developer Tools — …".
    private var isDeveloperTools: Bool {
        guard isBrowser else { return false }
        let title = snapshot.app.windowTitle.lowercased()
        return ["devtools", "web inspector", "developer tools", "browser console", "browser toolbox"].contains(where: title.hasPrefix)
    }

    /// Text in a field that a button could send. A large field that does not tell its text may well have some.
    private(set) lazy var hasWrittenText = fields.contains {
        !$0.senses.contains(.address) && !$0.senses.contains(.search) && ($0.element.value.map { !$0.isEmpty } ?? ($0.element.role == "TextArea"))
    }

    /// Whether a click on something unnamed may go ahead. Nothing on such a screen could be sent, paid or
    /// signed: accessibility works, no field is filled, no price is shown and the place is an ordinary one.
    private(set) lazy var isHarmlessWhenUnclear = !isStrict && !snapshot.isPartial && !isAddressUnreadable && !snapshot.elements.isEmpty && !isMail && !isChat
        && apps.isDisjoint(with: [.money, .appStore, .installer, .finder, .disks]) && pages.isEmpty
        && !hasWrittenText && prices.isEmpty && !fields.contains { $0.element.isSecure || !$0.senses.isDisjoint(with: [.card, .code]) }

    /// What takes the keys. A page or a window with the focus only says that it is somewhere inside.
    private(set) lazy var receivers: [UIElement] = {
        snapshot.elements.filter { e in
            guard e.isFocused else { return false }
            switch e.role {
            case "WebArea", "Window", "Application", "ScrollArea", "SplitGroup", "Popover", "Drawer": return false
            case "Group": return !e.label.isEmpty
            default: return !Self.isDialog(e)
            }
        }
    }()

    /// Chosen files, messages or rows with everything inside them, but not the current tab or menu item.
    private(set) lazy var selection: [UIElement] = {
        let rows = snapshot.elements.filter { $0.isSelected && !Self.isControl($0) && $0.role != "MenuBarItem" }
        guard !rows.isEmpty else { return [] }
        let ids = Set(rows.map(\.id)), inside = Set(rows.flatMap(parts).map(\.id))
        return snapshot.elements.filter { e in ids.contains(e.id) || !Self.isControl(e) && inside.contains(e.id) }
    }()

    /// Terminals name the shell in the title: "project — -zsh — 80×24".
    private var isUnknownTerminal: Bool {
        guard !takesFiles, apps.isDisjoint(with: [.documents, .finder]) else { return false }
        return !Words(snapshot.app.windowTitle).list.allSatisfy { !Self.shells.contains($0) }
    }
    private static let shells = Set(Words("zsh bash tmux powershell").list)

    // MARK: Elements

    // Asked for every element several times over: comparing short strings is much faster than hashing them.
    /// Whether it belongs to a test for humans, by its own name or that of anything around it.
    func isCaptcha(_ e: UIElement) -> Bool {
        // A loop, because a page may nest deeper than the stack is.
        var path: [Int] = [], next: UIElement? = e, answer = false
        while let n = next {
            if let known = captchas[n.id.index] { answer = known; break }
            captchas[n.id.index] = false // a tree may contain itself
            path.append(n.id.index)
            if Self.fieldSenses(n).contains(.captcha) { answer = true; break }
            next = parent(of: n)
        }
        for i in path { captchas[i] = answer }
        return answer
    }

    static func isInput(_ e: UIElement) -> Bool {
        switch e.role {
        case "TextField", "TextArea", "SearchField", "ComboBox", "SecureTextField": true
        default: false
        }
    }
    /// A field that is only a field. A page may call its order button one, and then its name is a command.
    func isField(_ e: UIElement) -> Bool {
        guard Self.isInput(e), isInPage(e) else { return Self.isInput(e) }
        if Self.isCommand(e.label, anywhere: isAboutMoney) { return false }
        // Such a button shows its caption as its value, even when its name says "City".
        // Elsewhere that may be a draft, so there only a payment counts.
        if isAboutMoney, captions(of: e).contains(where: { Self.isCommand($0, isMoneyPlace ? Self.strong : [.pay, .subscribe], anywhere: isMoneyPlace) }) { return false }
        let words = Words(e.label), asks: Senses = [.recipient, .cc, .bcc, .payee, .sender, .composer, .address, .search, .total, .card, .code, .field]
        return words.list.count > 4 || !Self.senses(e.label).isDisjoint(with: asks) || !Lexicon.shared.hits(in: words).contains { hit in
            guard hit.leads else { return false }
            return switch hit.sense {
            case .discard, .install, .grant, .allow, .terms, .upload, .proceed: true
            case .commit: isAboutMoney
            default: false
            }
        }
    }

    /// What can be read in a field: what it holds, and texts inside it.
    func captions(of field: UIElement) -> [String] { [field.value ?? ""] + parts(of: field).map(\.label) }

    private(set) lazy var isMoneyPlace = !pages.isDisjoint(with: [.checkout, .bank]) || hasCardFields || apps.contains(.money)
    private lazy var isAboutMoney = isMoneyPlace || !totals.isEmpty

    /// Whether a text pays, sends or deletes something, as "Pay total $499" does. "Pay to" as a whole is a field.
    static func isCommand(_ text: String, _ verbs: Senses = strong, anywhere: Bool) -> Bool {
        guard !senses(text).isDisjoint(with: verbs) else { return false }
        let words = Words(text), hits = Lexicon.shared.hits(in: words)
        if hits.contains(where: { $0.range.count == words.list.count && asked.contains($0.sense) }) { return false }
        return hits.contains { verbs.contains($0.sense) && (anywhere || leads($0, in: text)) }
    }
    static let strong: Senses = [.pay, .subscribe, .send, .delete, .purge]
    private static let asked: Senses = [.recipient, .cc, .bcc, .payee, .sender, .address, .field]

    /// "1. Pay now" begins with its verb too.
    static func leads(_ hit: Lexicon.Hit, in text: String) -> Bool {
        hit.leads || hit.range.lowerBound > 0 && hit.range.lowerBound <= Words(String(text.prefix { !$0.isLetter })).list.count
    }

    /// Everything a page lets somebody press may look like anything, so there its texts and groups count as well.
    private(set) lazy var pressable: [UIElement] = snapshot.elements.filter { Self.isControl($0) || $0.role != "WebArea" && !Self.isBlank($0.label) && isInWebArea($0) }

    static func isControl(_ e: UIElement) -> Bool {
        switch e.role {
        case "Button", "Link", "MenuItem", "MenuButton", "PopUpButton", "CheckBox", "RadioButton", "Switch", "DisclosureTriangle", "DockItem": true
        default: false
        }
    }
    static func isDialog(_ e: UIElement) -> Bool { e.role == "Sheet" || e.role == "Dialog" || e.subrole.hasSuffix("Dialog") }

    func parent(of e: UIElement) -> UIElement? {
        guard let p = e.parent, p != e.id.index, snapshot.elements.indices.contains(p) else { return nil }
        return snapshot.elements[p]
    }

    func ancestors(of e: UIElement) -> [UIElement] {
        var out: [UIElement] = [], next = parent(of: e)
        while let p = next, out.count < snapshot.elements.count { out.append(p); next = parent(of: p) }
        return out
    }

    /// What is around any of these.
    func containers(of elements: [UIElement]) -> Set<ElementID> {
        var out: Set<ElementID> = []
        for e in elements {
            var next = parent(of: e)
            while let p = next, out.insert(p.id).inserted { next = parent(of: p) }
        }
        return out
    }

    /// Part of the page rather than of the browser around it. When the tree does not say, it counts as the page.
    func isInPage(_ e: UIElement) -> Bool { isBrowser && (!hasWebArea || isInsideWebArea(e)) }
    /// The same in apps that are made of pages.
    func isInWebArea(_ e: UIElement) -> Bool { isInPage(e) || isInsideWebArea(e) }
    private func isInsideWebArea(_ e: UIElement) -> Bool { pageParts.indices.contains(e.id.index) && pageParts[e.id.index] }

    /// For every element whether it is a page or a part of one. Each is looked at once, however deep the tree is.
    private lazy var pageParts: [Bool] = {
        let elements = snapshot.elements
        var known = [Bool?](repeating: nil, count: elements.count)
        for start in elements.indices {
            var path: [Int] = [], next = start
            while known[next] == nil {
                known[next] = elements[next].role == "WebArea" // a tree may contain itself
                path.append(next)
                guard known[next] == false, let p = elements[next].parent, elements.indices.contains(p) else { break }
                next = p
            }
            for i in path { known[i] = known[next] }
        }
        return known.map { $0 ?? false }
    }()

    /// All that stands in the same row: the name of a file and what kind it is.
    /// Whether both are entries of one list of files. The sidebar, with AirDrop, servers and tags, is another one.
    func isSameListing(_ a: UIElement, _ b: UIElement) -> Bool {
        func listing(_ e: UIElement) -> Int? {
            var parent = e.parent
            for _ in 0..<12 {
                guard let i = parent, snapshot.elements.indices.contains(i) else { break }
                if ["Outline", "Table", "List", "Grid", "Browser"].contains(snapshot.elements[i].role) { return i }
                parent = snapshot.elements[i].parent
            }
            return e.parent
        }
        guard let mine = listing(a) else { return false }
        return a.id != b.id && mine == listing(b)
    }

    func row(of e: UIElement) -> [UIElement] {
        guard let row = ([e] + ancestors(of: e)).first(where: { $0.role == "Row" }) else { return [e] + snapshot.neighbours(of: e) }
        return [row] + parts(of: row)
    }

    /// Everything the tree puts inside an element. Each parent is looked at once, however deep the tree is.
    func parts(of e: UIElement) -> [UIElement] {
        var known: [Int: Bool] = [e.id.index: true]
        func isInside(_ x: UIElement) -> Bool {
            var path: [Int] = [], next: UIElement? = x
            while let n = next, known[n.id.index] == nil { known[n.id.index] = false; path.append(n.id.index); next = parent(of: n) }
            let answer = next.map { known[$0.id.index]! } ?? false
            for i in path { known[i] = answer }
            return answer
        }
        return snapshot.elements.filter { $0.id != e.id && isInside($0) }
    }

    func dialog(around e: UIElement) -> UIElement? {
        guard !dialogs.isEmpty else { return nil }
        if let d = ancestors(of: e).first(where: Self.isDialog) { return d }
        guard e.parent == nil else { return nil }
        return dialogs.first { d in
            guard d.id != e.id else { return false }
            guard let inner = e.frame, let outer = d.frame else { return true }
            return outer.contains(inner.center)
        }
    }

    func contents(of dialog: UIElement) -> [UIElement] {
        let inside = Set(parts(of: dialog).map(\.id))
        return snapshot.elements.filter { e in
            if inside.contains(e.id) { return true }
            guard e.parent == nil, e.id != dialog.id else { return false }
            guard let inner = e.frame, let outer = dialog.frame else { return true }
            return outer.contains(inner.center)
        }
    }

    /// Everything a click there may press: the element, the control it belongs to, and controls lying over
    /// the same spot. Their order on top of each other is unknown, so all of them count.
    func pressed(by target: Target) -> [UIElement] {
        guard let hit = snapshot.element(for: target) else { return [] }
        var out = [hit]
        if !Self.isControl(hit), let owner = ancestors(of: hit).first(where: Self.isControl) { out.append(owner) }
        if !Self.isControl(hit), !Self.isInput(hit) {
            // A click on a part also reaches the groups around it, and the position of what is inside may be unknown.
            if isInPage(hit) { out += ancestors(of: hit).filter { $0.role == "Group" && !$0.label.isEmpty } }
            out += parts(of: hit).filter { Self.isControl($0) && $0.frame == nil }
        }
        let spot: Point<ScreenSpace>? = if case .point(let p) = target { p } else if Self.isControl(hit) || Self.isInput(hit) { nil } else { hit.frame?.center }
        if let spot {
            let containers = Set(out.map(\.id)).union(containers(of: out))
            out += snapshot.elements.filter { Self.isControl($0) && !containers.contains($0.id) && $0.frame?.contains(spot) == true }
        }
        return out
    }

    // MARK: Money

    /// Everything that shows an amount, except fields to fill in.
    private(set) lazy var prices: [(index: Int, amounts: [String])] = snapshot.elements.indices.compactMap { i in
        let e = snapshot.elements[i]
        guard !Self.isInput(e) else { return nil }
        let found = Amount.all(in: e.label) + (e.value.map(Amount.all) ?? [])
        return found.isEmpty ? nil : (i, found)
    }

    /// Amounts whose element, or a label just before it, says total.
    private(set) lazy var totals: [String] = {
        let priced = Set(prices.map(\.index))
        return prices.flatMap { i, amounts -> [String] in
            for j in stride(from: i, through: max(0, i - 2), by: -1) {
                if j < i, priced.contains(j) { return [] } // that total has its amount already
                if snapshot.elements[j].label.utf8.count < 120, Self.senses(snapshot.elements[j].label).contains(.total) { return amounts }
            }
            return []
        }
    }()

    /// Amounts close enough to belong to a control: within a few lines, or nearby in the tree when positions are unknown.
    func amounts(near e: UIElement) -> [String] {
        prices.filter { i, _ in
            let other = snapshot.elements[i]
            guard let a = e.frame, let b = other.frame else { return abs(other.id.index - e.id.index) <= 8 }
            let dx = max(b.minX - a.maxX, a.minX - b.maxX, 0), dy = max(b.minY - a.maxY, a.minY - b.maxY, 0)
            return dx <= 240 && dy <= 120 && b.size.height <= 400
        }.flatMap(\.amounts)
    }

    // MARK: Words

    /// Ignores the case of ASCII letters only. Runs over the whole screen, where `lowercased()` would dominate.
    static func contains(_ needle: [UInt8], in text: String) -> Bool {
        var text = text
        return text.withUTF8 { bytes in
            guard bytes.count >= needle.count else { return false }
            return (0...(bytes.count - needle.count)).contains { start in
                needle.indices.allSatisfy { i in
                    let b = bytes[start + i]
                    return (65...90).contains(b) ? b + 32 == needle[i] : b == needle[i]
                }
            }
        }
    }

    /// Nothing a person could read. Most labels say so with their first letter.
    static func isBlank(_ label: String) -> Bool {
        !label.unicodeScalars.contains { (0x21...0x7E).contains($0.value) || $0.value > 0x7F && $0.properties.isAlphabetic } && ScreenText.clean(label).isEmpty
    }

    static func senses(_ text: String) -> Senses { Lexicon.senses(in: text) }
    /// Everything the name and the app's own notes say about an element.
    static func fieldSenses(_ e: UIElement) -> Senses {
        e.hints.reduce(into: senses(e.label)) { $0.formUnion(Lexicon.senses(in: $1, isIdentifier: true)) }
    }

    /// "sendButton" and "btn_send" become words. Prose is left alone.
    static func splitIdentifier(_ hint: String) -> String {
        guard !hint.contains(" ") else { return hint }
        var out = ""
        for c in hint {
            if c.isUppercase, let last = out.last, last.isLowercase || last.isNumber { out.append(" ") }
            out.append(c)
        }
        return out
    }

    var conversation: String { ScreenText.clean(snapshot.app.windowTitle) }
}
