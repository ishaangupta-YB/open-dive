import Foundation

extension RiskAssessment.Detail {
    /// Names the policy uses. A grant is bound to the recipients and the site.
    public enum Name {
        /// `shownRecipient` is only written on the screen: the name on a chip, or text beside "To". Whoever sent
        /// the page or the letter may have chosen it, so no grant is given or used for it.
        public static let shownRecipient = "recipient as shown"
        public static let recipient = "recipient", cc = "cc", bcc = "bcc", payee = "payee", conversation = "conversation"
        public static let amount = "amount", text = "text", file = "file", site = "site", address = "address", account = "account"
        /// A choice made somewhere on the page, such as "Repeat every month".
        public static let option = "option"
        /// Where a slider stands. It may also be the position in a film, which moves by itself.
        public static let slider = "slider"
        /// Whatever else can be read in the dialog or form that is about to be sent.
        public static let shown = "shown"
        /// What a dialog asks, or the row an unlabelled choice belongs to.
        public static let question = "question", item = "item"
    }
    public var isRecipient: Bool { [Name.recipient, Name.shownRecipient, Name.cc, Name.bcc, Name.payee, Name.conversation].contains(name) }
}

/// What exactly the person is approving. An approval is void as soon as any of this differs, so it holds
/// everything that matters and nothing that changes by itself: no clocks, counters or caret.
struct ApprovalDetails {
    typealias Detail = RiskAssessment.Detail
    let scene: Scene

    func details(of action: Action, kind: RiskKind) -> [Detail] {
        var out: [Detail] = []
        func add(_ name: String, _ value: String, _ origin: Detail.Origin? = nil) { append(name, Self.tidy(value), origin) }
        func append(_ name: String, _ value: String, _ origin: Detail.Origin?) {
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

        var account: String?
        func keep(_ e: UIElement, _ value: String, _ senses: Senses, as name: String) {
            if senses.contains(.sender) { account = value }
            else if !senses.isDisjoint(with: [.card, .code]) { return }
            else if senses.contains(.total) || !Amount.all(in: value).isEmpty && value.count < 30 { add(Detail.Name.amount, value, scene.user.contain(amount: value) ? .user : .screen) }
            else if name == Detail.Name.option, !e.label.isEmpty { add(name, "\(e.label): \(value)") }
            else { add(name, value) }
        }

        // Every filled field on show goes along, whatever the button is called. A deletion sends none of them.
        for (field, senses) in scene.fields where !field.isSecure && kind != .delete {
            let value = field.value ?? ""
            if senses.contains(.address) || !scene.isInPage(field) && scene.isBrowser || Scene.isSearch(field) { continue }
            if let name = Self.recipientName(senses) {
                // Chosen recipients are often separate elements inside the field.
                for chip in scene.snapshot.elements where chip.parent == field.id.index && !Scene.isInput(chip) {
                    let hidden = chip.hints.flatMap(UserWords.emails).filter { !chip.label.lowercased().contains($0) }
                    add(Detail.Name.shownRecipient, hidden.isEmpty ? chip.label : "\(chip.label) (\(hidden.joined(separator: ", ")))")
                }
                for part in Self.recipients(in: value) { add(name, part) }
            } else {
                keep(field, value, senses, as: field.role == "ComboBox" ? Detail.Name.option : Detail.Name.text)
            }
        }
        let form = element.flatMap { self.form(around: $0, kind) }
        for choice in scene.choices where scene.isInPage(choice) || !scene.isBrowser {
            let value = choice.value ?? ""
            switch choice.role {
            case "CheckBox", "RadioButton", "Switch": if !["0", "false", "off"].contains(value.lowercased()) { add(Detail.Name.option, caption(of: choice)) }
            // Where money is due, a slider may be the amount.
            case "Slider": add(kind == .pay && form?.contains { $0.id == choice.id } == true ? Detail.Name.option : Detail.Name.slider, "\(choice.label): \(value)")
            default:
                let senses = Scene.fieldSenses(choice)
                if let name = Self.recipientName(senses) { add(name, value) } else { keep(choice, value, senses, as: Detail.Name.option) }
            }
        }
        // Mail programs show a letter as a web page.
        if !scene.isBrowser, kind != .delete {
            for area in scene.snapshot.elements where area.role == "WebArea" {
                add(Detail.Name.text, scene.contents(of: area).filter { !Scene.isControl($0) && !Scene.isInput($0) }.map(\.label).filter { !$0.isEmpty }.joined(separator: " "))
            }
        }
        if case .type(let text, _) = action { add(Detail.Name.text, text, typed(text)) }
        if case .setValue(_, let text) = action { add(Detail.Name.text, text, typed(text)) }

        if kind == .pay || kind == .send { for (name, value) in stated(beside: element) { add(name == Detail.Name.payee ? name : Detail.Name.shownRecipient, value) } }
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
        if let form {
            for e in form where e.isSelected && !Scene.isControl(e) { add(Detail.Name.item, e.label.isEmpty ? e.value ?? "" : e.label) }
            // Buttons too: a page may draw its own drop-down as one that shows what was chosen.
            let set = Set(scene.choices.map(\.id.index))
            var shown: [String] = []
            for e in form where e.id != element?.id && !Scene.isInput(e) && !set.contains(e.id.index) {
                let name = Self.tidy(Scene.isBlank(e.label) ? e.hints.joined(separator: " ") : e.label)
                if !name.isEmpty { shown.append(name) }
                if let value = e.value, !value.isEmpty { shown.append(Self.tidy(value)) }
            }
            append(Detail.Name.shown, shown.joined(separator: " · "), .screen)
        }
        if let element {
            if let dialog = scene.dialog(around: element) {
                let words = ([dialog.label] + scene.contents(of: dialog).filter { $0.role == "StaticText" || $0.role == "Heading" }.map(\.label)).filter { !$0.isEmpty }
                add(Detail.Name.question, words.joined(separator: " "))
            } else if kind != .pay {
                if let row = scene.ancestors(of: element).first(where: { ["Row", "Cell", "Group", "Article", "ListItem"].contains($0.role) && !$0.label.isEmpty }) { add(Detail.Name.item, row.label) }
                if let heading = scene.snapshot.elements.prefix(while: { $0.id != element.id }).last(where: { $0.role == "Heading" && !$0.label.isEmpty }) { add(Detail.Name.item, heading.label) }
                if !Scene.isControl(element), !Scene.isInput(element) { add(Detail.Name.item, element.label) }
                // "Folder A" and then a button.
                if kind == .delete, !out.contains(where: { $0.name == Detail.Name.item }),
                   let text = scene.snapshot.elements.prefix(while: { $0.id != element.id }).last(where: { !Scene.isControl($0) && !Scene.isInput($0) && $0.role != "WebArea" && !Scene.isBlank($0.label) }) { add(Detail.Name.item, text.label) }
            }
        }
        if let account = account ?? signedIn { add(Detail.Name.account, account) }
        return out
    }

    /// The dialog or form a control belongs to, when money, a recipient or a message goes out with it.
    ///
    /// Beside a message still being written the rest of a page is somebody else's: a feed, a film, an inbox. So a
    /// form there has to be marked as one. A page that only reviews or that takes payments is one as a whole: the
    /// address often stands far from the total.
    private func form(around e: UIElement, _ kind: RiskKind) -> [UIElement]? {
        guard [.pay, .send, .upload, .sharing].contains(kind) else { return nil }
        if let dialog = scene.dialog(around: e) { return scene.contents(of: dialog) }
        let isPayment = kind == .pay && (!scene.isInPage(e) || !scene.pages.isDisjoint(with: [.checkout, .bank]) || scene.hasCardFields)
        if !isPayment, !scene.isInPage(e) { return nil }
        // The smallest group around the control that also holds the total, or else something filled in.
        let elements = scene.snapshot.elements
        let anchors = kind == .pay && !scene.totals.isEmpty ? scene.prices.filter { !Set($0.amounts).isDisjoint(with: scene.totals) }.map { elements[$0.index] }
            : scene.fields.filter { $0.senses.isDisjoint(with: [.search, .address]) }.map(\.element).filter { $0.value?.isEmpty == false }
        let around = scene.containers(of: anchors)
        if !isPayment, let group = scene.ancestors(of: e).first(where: { $0.role != "WebArea" && around.contains($0.id) }) { return scene.parts(of: group) }
        guard isPayment || (kind == .pay ? !anchors.isEmpty || !stated(beside: e).isEmpty : !scene.hasWrittenText) else { return nil }
        let inPage = scene.isInPage(e)
        return elements.filter { scene.isInPage($0) == inPage && $0.role != "WebArea" }
    }

    /// A box without a name is called after the text beside it.
    private func caption(of box: UIElement) -> String {
        guard Scene.isBlank(box.label) else { return box.label }
        let elements = scene.snapshot.elements, i = box.id.index
        let beside = [i + 1, i - 1].lazy.filter(elements.indices.contains).map { elements[$0] }.first { !Scene.isControl($0) && !Scene.isInput($0) && !Scene.isBlank($0.label) }
        return beside?.label ?? "an unnamed box (number \(i))"
    }

    /// Recipients on a page that only reviews them: "Payee" with "Acme Ltd" after it, or "To: ann@example.com".
    /// The name after "Pay to" may stand on a button, the drop-down of the page.
    private func stated(beside pressed: UIElement?) -> [(String, String)] {
        let elements = scene.snapshot.elements
        return elements.indices.compactMap { i in
            let label = elements[i].label
            guard elements[i].id != pressed?.id, !Scene.isInput(elements[i]), label.utf8.count < 300 else { return nil }
            let colon = label.utf8.contains { $0 == 0x3A || $0 == 0xEF } ? label.unicodeScalars.firstIndex { $0 == ":" || $0 == "：" } : nil, head = colon.map { String(label[..<$0]) } ?? label
            if colon == nil, Scene.isControl(elements[i]) { return nil }
            // The names of such fields are short, and every other text on the screen would be looked up too.
            guard head.utf8.count < 40, let name = Self.recipientName(Scene.senses(head)) else { return nil }
            let own = colon.map { label[label.index(after: $0)...].trimmingCharacters(in: .whitespaces) } ?? ""
            if !own.isEmpty { return (name, own) }
            if let value = elements[i].value, !value.isEmpty { return (name, value) }
            if Scene.isControl(elements[i]) { return nil }
            // Past a picture or an empty box, but not far.
            guard let next = elements[(i + 1)...].prefix(4).first(where: { $0.role != "Image" && !Scene.isBlank($0.label) || Scene.isInput($0) }), next.id != pressed?.id, !Scene.isInput(next) else { return nil }
            return (name, next.label)
        }
    }

    private static func recipientName(_ senses: Senses) -> String? {
        if senses.contains(.bcc) { Detail.Name.bcc } else if senses.contains(.cc) { Detail.Name.cc }
        else if senses.contains(.payee) { Detail.Name.payee } else if senses.contains(.recipient) { Detail.Name.recipient } else { nil }
    }

    private func typed(_ text: String) -> Detail.Origin {
        if scene.user.contain(text) { return .user }
        let wanted = Array(Self.tidy(text).lowercased().utf8)
        let isOnScreen = wanted.count >= 4 && scene.snapshot.elements.contains { Scene.contains(wanted, in: $0.label) || Scene.contains(wanted, in: $0.value ?? "") }
        return isOnScreen ? .screen : .model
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
    static func tidy(_ s: String) -> String {
        // Most texts on a page are plain letters already, and cleaning is slow. A quote or a stray space needs it.
        var last: UInt32 = 0x20
        let isPlain = s.unicodeScalars.allSatisfy { u in
            defer { last = u.value }
            return switch u.value {
            case 0x20: last != 0x20
            case 0x22: false
            case 0x21...0x7E, 0xA1...0xAC, 0xAE...0x24F, 0x400...0x481, 0x621...0x66D, 0x900...0x97F, 0x2010...0x2027, 0x20A0...0x20BF, 0x3001...0x3003, 0x3041...0x3096, 0x30A1...0x30FF, 0x4E00...0x9FFF, 0xAC00...0xD7A3: true
            default: false
            }
        }
        return isPlain && last != 0x20 ? s : ScreenText.clean(s)
    }
}
