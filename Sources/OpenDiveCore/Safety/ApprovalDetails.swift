import Foundation

extension RiskAssessment.Detail {
    /// Names the policy uses. A grant is bound to the recipients and the site.
    public enum Name {
        public static let recipient = "recipient", cc = "cc", bcc = "bcc", payee = "payee", conversation = "conversation"
        public static let amount = "amount", text = "text", file = "file", site = "site", address = "address", account = "account"
        /// What a dialog asks, or the row an unlabelled choice belongs to.
        public static let question = "question", item = "item"
    }
    public var isRecipient: Bool { [Name.recipient, Name.cc, Name.bcc, Name.payee, Name.conversation].contains(name) }
}

/// What exactly the person is approving. An approval is void as soon as any of this differs, so it holds
/// everything that matters and nothing that changes by itself: no clocks, counters or caret.
struct ApprovalDetails {
    typealias Detail = RiskAssessment.Detail
    let scene: Scene

    func details(of action: Action, kind: RiskKind) -> [Detail] {
        var out: [Detail] = []
        func add(_ name: String, _ value: String, _ origin: Detail.Origin? = nil) {
            let value = Self.tidy(value)
            guard !value.isEmpty, !out.contains(where: { $0.name == name && $0.value == value }) else { return }
            out.append(Detail(name: name, value: value, origin: origin ?? (scene.user.contain(value) ? .user : .screen)))
        }

        if case .openURL(let url) = action {
            let address = WebAddress(url)
            add(Detail.Name.site, address.host, scene.user.name(address) ? .user : .model)
            add(Detail.Name.address, url.absoluteString, scene.user.contain(url.absoluteString) ? .user : .model)
            return out
        }
        if case .openApp(let name) = action {
            add(Detail.Name.file, name, scene.user.contain(name) ? .user : .model)
            return out
        }
        let element = action.target.flatMap { scene.snapshot.element(for: $0) } ?? scene.focused
        if let address = scene.address, address.isWeb { add(Detail.Name.site, address.host, scene.user.name(address) ? .user : .screen) }

        // Every filled field on show goes along, whatever the button is called. A deletion sends none of them.
        var account: String?
        for (field, senses) in scene.fields where !field.isSecure && kind != .delete {
            let value = field.value ?? ""
            if senses.contains(.address) || !scene.isInPage(field) && scene.isBrowser || isSearch(field, senses) { continue }
            if let name = Self.recipientName(senses) {
                // Chosen recipients are often separate elements inside the field.
                for chip in scene.snapshot.elements where chip.parent == field.id.index && !Scene.isInput(chip) { add(name, chip.label) }
                for part in Self.recipients(in: value) { add(name, part) }
            } else if senses.contains(.sender) {
                account = value
            } else if !senses.isDisjoint(with: [.card, .code]) {
                continue
            } else if senses.contains(.total) || !Amount.all(in: value).isEmpty && value.count < 30 {
                add(Detail.Name.amount, value, scene.user.contain(amount: value) ? .user : .screen)
            } else {
                add(Detail.Name.text, value)
            }
        }
        if case .type(let text, _) = action { add(Detail.Name.text, text, typed(text)) }
        if case .setValue(_, let text) = action { add(Detail.Name.text, text, typed(text)) }

        if kind == .pay || kind == .send { for (name, value) in stated { add(name, value) } }
        if kind == .pay, let element {
            for amount in amounts(for: element) { add(Detail.Name.amount, amount, scene.user.contain(amount: amount) ? .user : .screen) }
        }
        if scene.isChat, kind == .send || kind == .upload { add(Detail.Name.conversation, scene.conversation) }
        if kind == .send || kind == .upload {
            for file in scene.snapshot.elements where !Scene.isInput(file) && Self.isFileName(file.label) { add(Detail.Name.file, file.label) }
        }
        // What a deletion or an "Open" is about.
        if element.map({ scene.dialog(around: $0) == nil }) ?? true, [.delete, .install, .upload].contains(kind) {
            for e in scene.selection { add(Detail.Name.item, e.label.isEmpty ? e.value ?? "" : e.label) }
        }
        if let element {
            if let dialog = scene.dialog(around: element) {
                let words = ([dialog.label] + scene.contents(of: dialog).filter { $0.role == "StaticText" || $0.role == "Heading" }.map(\.label)).filter { !$0.isEmpty }
                add(Detail.Name.question, words.joined(separator: " "))
            } else if kind == .delete || kind == .unknown || kind == .install {
                if let row = scene.ancestors(of: element).first(where: { ["Row", "Cell", "Group", "Article", "ListItem"].contains($0.role) && !$0.label.isEmpty }) { add(Detail.Name.item, row.label) }
                if !Scene.isControl(element), !Scene.isInput(element) { add(Detail.Name.item, element.label) }
            }
        }
        if let account = account ?? signedIn { add(Detail.Name.account, account) }
        return out
    }

    /// Recipients on a page that only reviews them: "Payee" with "Acme Ltd" after it, or "To: ann@example.com".
    private var stated: [(String, String)] {
        let elements = scene.snapshot.elements
        return elements.indices.compactMap { i in
            let label = elements[i].label
            guard !Scene.isControl(elements[i]), !Scene.isInput(elements[i]), label.utf8.count < 300 else { return nil }
            let colon = label.utf8.contains { $0 == 0x3A || $0 == 0xEF } ? label.unicodeScalars.firstIndex { $0 == ":" || $0 == "：" } : nil, head = colon.map { String(label[..<$0]) } ?? label
            // The names of such fields are short, and every other text on the screen would be looked up too.
            guard head.utf8.count < 40, let name = Self.recipientName(Scene.senses(head)) else { return nil }
            let own = colon.map { label[label.index(after: $0)...].trimmingCharacters(in: .whitespaces) } ?? ""
            if !own.isEmpty { return (name, own) }
            if let value = elements[i].value, !value.isEmpty { return (name, value) }
            guard i + 1 < elements.count, !Scene.isControl(elements[i + 1]), !Scene.isInput(elements[i + 1]), !elements[i + 1].label.isEmpty else { return nil }
            return (name, elements[i + 1].label)
        }
    }

    private static func recipientName(_ senses: Senses) -> String? {
        if senses.contains(.bcc) { Detail.Name.bcc } else if senses.contains(.cc) { Detail.Name.cc }
        else if senses.contains(.payee) { Detail.Name.payee } else if senses.contains(.recipient) { Detail.Name.recipient } else { nil }
    }

    private func typed(_ text: String) -> Detail.Origin {
        if scene.user.contain(text) { return .user }
        let wanted = Self.tidy(text)
        let isOnScreen = wanted.count >= 4 && scene.snapshot.elements.contains { Self.tidy($0.label + " " + ($0.value ?? "")).contains(wanted) }
        return isOnScreen ? .screen : .model
    }

    private func isSearch(_ field: UIElement, _ senses: Senses) -> Bool {
        field.role == "SearchField" || field.subrole.hasSuffix("SearchField") || senses == [.search]
    }

    /// The price on the button, then totals, then prices beside it. Only when there is none of these does
    /// every price on the page count, because pages rotate prices in advertisements.
    private func amounts(for element: UIElement) -> [String] {
        var out = Amount.all(in: element.label) + scene.totals
        if out.isEmpty { out = scene.amounts(near: element) }
        if out.isEmpty { out = scene.prices.flatMap(\.amounts) }
        return out
    }

    /// "Google Account: Ann (ann@example.com)" and the like.
    private var signedIn: String? {
        scene.snapshot.elements.lazy.filter { !Scene.isInput($0) && $0.label.utf8.contains(UInt8(ascii: "@")) && ["account", "konto", "compte", "cuenta", "conta", "アカウント", "帐号", "帳戶", "계정", "аккаунт", "hesab", "حساب", "खाता"].contains(where: $0.label.lowercased().contains) }
            .compactMap { UserWords.emails(in: $0.label).first }.first
    }

    private static func recipients(in value: String) -> [String] {
        // U+FFFC stands for a chip drawn inside the text.
        value.split { $0 == "," || $0 == ";" || $0.isNewline || $0 == "\u{FFFC}" }.map(String.init)
    }

    static func isFileName(_ label: String) -> Bool {
        guard label.utf8.contains(UInt8(ascii: ".")) else { return false }
        let name = ScreenText.clean(label)
        guard name.count < 200, let dot = name.lastIndex(of: "."), dot != name.startIndex else { return false }
        return Assessor.isProgram(name) || ["pdf", "doc", "docx", "xls", "xlsx", "csv", "ppt", "pptx", "pages", "numbers", "key", "txt", "rtf", "md", "zip", "gz", "7z", "rar", "jpg", "jpeg",
                                            "png", "heic", "gif", "webp", "svg", "mov", "mp4", "mp3", "m4a", "wav", "json", "xml", "html", "eml", "ics", "vcf", "sql", "sqlite", "p12", "pem", "env"]
            .contains(name[name.index(after: dot)...].lowercased())
    }

    /// Whole and readable. Not shortened: the person approves all of it, and a change at the end must count.
    private static func tidy(_ s: String) -> String { ScreenText.clean(s) }
}
