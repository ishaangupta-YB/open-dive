import Foundation

/// One snapshot as the policy reads it: what kind of place it is, and how its elements relate.
struct Scene {
    let snapshot: Snapshot
    let task: TaskContext
    let apps: Set<Places.Kind>
    let address: WebAddress?
    let pages: Set<Places.Page>
    let user: UserWords
    let isBrowser: Bool
    /// A browser's full-page warning that a site is not who it claims to be.
    let isWarning: Bool
    private let hasWebArea: Bool

    init(_ snapshot: Snapshot, _ task: TaskContext) {
        self.snapshot = snapshot
        self.task = task
        apps = Places.kinds(ofApp: snapshot.app.bundleID)
        address = snapshot.app.url.flatMap(WebAddress.init)
        pages = address.map(Places.kinds(of:)) ?? []
        user = UserWords(task.userText)
        isBrowser = apps.contains(.browser) || address != nil
        isWarning = isBrowser && Self.senses(snapshot.app.windowTitle).contains(.warning)
        hasWebArea = isBrowser && snapshot.elements.contains { $0.role == "WebArea" }
    }

    var isStrict: Bool { task.trust == .strict }
    var isChat: Bool { apps.contains(.chat) || pages.contains(.chat) }
    var isMail: Bool { apps.contains(.mail) || pages.contains(.mail) }
    var isCode: Bool { apps.contains(.shell) || apps.contains(.editor) || pages.contains(.shell) || isDeveloperTools }
    var focused: UIElement? { snapshot.elements.first(where: \.isFocused) }

    /// Undocked browser developer tools: "DevTools - example.com", "Web Inspector — …", "Developer Tools — …".
    private var isDeveloperTools: Bool {
        guard isBrowser else { return false }
        let title = snapshot.app.windowTitle.lowercased()
        return ["devtools", "web inspector", "developer tools", "browser console", "browser toolbox"].contains(where: title.hasPrefix)
    }

    // MARK: Elements

    static func isInput(_ e: UIElement) -> Bool { ["TextField", "TextArea", "SearchField", "ComboBox", "SecureTextField"].contains(e.role) }
    static func isControl(_ e: UIElement) -> Bool {
        ["Button", "Link", "MenuItem", "MenuButton", "PopUpButton", "CheckBox", "RadioButton", "Switch", "DisclosureTriangle", "DockItem"].contains(e.role)
    }
    static func isDialog(_ e: UIElement) -> Bool { e.role == "Sheet" || e.role == "Dialog" || e.subrole.hasSuffix("Dialog") }

    func parent(of e: UIElement) -> UIElement? {
        guard let p = e.parent, p != e.id.index, snapshot.elements.indices.contains(p) else { return nil }
        return snapshot.elements[p]
    }

    func ancestors(of e: UIElement) -> [UIElement] {
        var out: [UIElement] = [], next = parent(of: e)
        while let p = next, out.count < 64 { out.append(p); next = parent(of: p) }
        return out
    }

    /// Part of the page rather than of the browser around it. When the tree does not say, it counts as the page.
    func isInPage(_ e: UIElement) -> Bool {
        isBrowser && (!hasWebArea || e.role == "WebArea" || ancestors(of: e).contains { $0.role == "WebArea" })
    }

    func dialog(around e: UIElement) -> UIElement? {
        if let d = ancestors(of: e).first(where: Self.isDialog) { return d }
        guard e.parent == nil else { return nil }
        return snapshot.elements.first { d in
            guard Self.isDialog(d), d.id != e.id else { return false }
            guard let inner = e.frame, let outer = d.frame else { return true }
            return outer.contains(inner.center)
        }
    }

    func contents(of dialog: UIElement) -> [UIElement] {
        snapshot.elements.filter { e in
            if e.id == dialog.id { return false }
            if ancestors(of: e).contains(where: { $0.id == dialog.id }) { return true }
            guard e.parent == nil else { return false }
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
        let spot: Point<ScreenSpace>? = if case .point(let p) = target { p } else if Self.isControl(hit) || Self.isInput(hit) { nil } else { hit.frame?.center }
        if let spot {
            let containers = Set((out + out.flatMap(ancestors)).map(\.id))
            out += snapshot.elements.filter { Self.isControl($0) && !containers.contains($0.id) && $0.frame?.contains(spot) == true }
        }
        return out
    }

    /// Text close enough to belong to a control: within a few lines of it, or a neighbour in the tree when positions are unknown.
    func neighbours(of e: UIElement, within distance: Double) -> [UIElement] {
        guard let frame = e.frame, let i = snapshot.elements.firstIndex(where: { $0.id == e.id }) else {
            return snapshot.elements.filter { abs($0.id.index - e.id.index) <= 8 }
        }
        return snapshot.elements.indices.filter { n in
            guard let other = snapshot.elements[n].frame else { return abs(n - i) <= 8 }
            let dx = max(other.minX - frame.maxX, frame.minX - other.maxX, 0), dy = max(other.minY - frame.maxY, frame.minY - other.maxY, 0)
            return dx <= distance * 2 && dy <= distance && other.size.height <= 400
        }.map { snapshot.elements[$0] }
    }

    // MARK: Words

    static func senses(_ text: String) -> Set<Sense> { Set(Lexicon.shared.hits(in: Words(text)).map(\.sense)) }
    /// What a field is for, from its name and from what the app says about it.
    static func fieldSenses(_ e: UIElement) -> Set<Sense> { ([e.label] + e.hints.map(splitIdentifier)).reduce(into: []) { $0.formUnion(senses($1)) } }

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

    /// Titles count unread messages: "(3) Ann" and "Ann — 3 new items" are the same conversation.
    var conversation: String {
        var title = ScreenText.clean(snapshot.app.windowTitle)
        title = title.replacingOccurrences(of: "^\\(\\d+\\+?\\)\\s*|^[*•!]\\s*|,?\\s*[-–—]?\\s*\\d+ (new|unread)[^-–—]*", with: "", options: .regularExpression)
        return title.trimmingCharacters(in: .whitespaces)
    }
}
