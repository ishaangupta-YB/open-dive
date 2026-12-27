import Foundation

/// The rules, one kind of action at a time. Each returns the strictest thing it finds.
struct Assessor {
    let scene: Scene
    let ownBundleID: String

    private var snapshot: Snapshot { scene.snapshot }

    func assess(_ action: Action) -> RiskAssessment {
        switch action {
        // These leave the app in front alone, so they stay possible when that app is off limits.
        case .wait: return .init(.run, "waiting")
        case .openApp(let name): return opening(app: name)
        case .openURL(let url): return Links(scene: scene).opening(WebAddress(url), as: url.absoluteString)
        default: break
        }
        if let refusal = forbidden(action) { return refusal }
        switch action {
        case .click(let target, let button, let count, let modifiers): return click(target, button: button, count: count, modifiers: modifiers)
        case .drag(let from, let to): return drag(from: from, to: to)
        case .type(let text, let target): return typing(text, into: target)
        case .setValue(let id, let text):
            guard let field = snapshot.element(id) else { return .init(.confirm, "the field could not be identified", kind: .unknown) }
            if Scene.isInput(field) { return typing(text, into: .element(id)) }
            // Choosing an entry of a pop-up is pressing it, and its name says what it does.
            var entry = field
            (entry.role, entry.label, entry.hints) = ("MenuItem", text, [])
            return .stricter(.init(.runUndoable, "changing a setting", kind: .edit), activating(field.role == "PopUpButton" ? [field, entry] : [field]))
        case .key(let key, let modifiers): return pressing(key, modifiers)
        default: return .init(.run, "looking around")
        }
    }

    // MARK: Places nothing may touch

    private func forbidden(_ action: Action) -> RiskAssessment? {
        let app = snapshot.app.bundleID.lowercased(), own = ownBundleID.lowercased()
        if app == own || app.hasPrefix(own + ".") { return .init(.never, "this is our own window", kind: .ownWindow) }
        if scene.apps.contains(.systemPrompt) { return .init(.never, "system settings and security prompts are yours to handle", kind: .security) }
        if scene.apps.contains(.secrets) || scene.pages.contains(.secrets) { return .init(.never, "this app holds passwords", kind: .credentials) }
        let looksOnly = if case .scroll = action { true } else if case .hover = action { true } else { false }
        if looksOnly { return nil }
        if scene.apps.contains(.shell) { return .init(.never, "commands and scripts are yours to run", kind: .terminal) }
        if scene.apps.contains(.remote) || scene.pages.contains(.remote) {
            return .init(.never, "this shows another device, where nothing can be checked before acting", kind: .unknown)
        }
        if scene.pages.contains(.securitySettings) { return .init(.never, "these settings protect you and are yours to change", kind: .security) }
        return nil
    }

    private func opening(app name: String) -> RiskAssessment {
        if Places.isSecretStore(named: name) { return .init(.never, "this app holds passwords", kind: .credentials) }
        if name.contains("/") { return .init(.confirmPhysically, "this starts a program from a file", kind: .install) }
        return .init(.run, "opening an app")
    }

    private var siteWarning: RiskAssessment { .init(.never, "the browser warns that this site is not who it says it is", kind: .security) }

    // MARK: Pointer

    private func click(_ target: Target, button: MouseButton, count: Int, modifiers: Modifiers) -> RiskAssessment {
        let pressed = scene.pressed(by: target)
        guard let element = pressed.first else {
            // A canvas shows nothing to accessibility. Asking for every stroke would only teach people to say yes.
            let isCanvas = if case .point = target { scene.isHarmlessWhenUnclear } else { false }
            return .init(isCanvas ? .runUndoable : .confirm, "nothing identifiable at that spot", kind: .unknown)
        }
        if scene.isCode, button == .middle { return .init(.never, "a middle click pastes here", kind: .terminal) }
        // Only opens a menu, whose items are judged when they are clicked.
        if button == .right, pressed.allSatisfy({ !isCaptcha($0) }) { return .init(.run, "opening a menu") }
        var worst = activating(pressed)
        // A page names its button for assistive software as it likes. What a person reads on it counts as well.
        if scene.isInPage(element), Scene.isControl(element) {
            for text in scene.parts(of: element) where !Scene.isControl(text) && !Scene.isInput(text) { worst = .stricter(worst, named(text)) }
        }
        if count > 1, scene.takesFiles, let dialog = scene.dialog(around: element), !scene.isInPage(dialog) || dialog.role == "Sheet" { worst = .stricter(worst, handingOver) }
        // The click may land anywhere in the row of a file.
        if count > 1 ? pressed.flatMap(scene.row).contains(where: isProgram) : scene.isBrowser && element.role != "Link" && pressed.contains(where: isProgram) {
            worst = .stricter(worst, .init(.confirmPhysically, "this may start a program", kind: .install))
        }
        return worst
    }

    /// Everything that activates something comes through here: clicks, drags, Return, the space bar and typing into a button.
    private func activating(_ elements: [UIElement]) -> RiskAssessment {
        elements.map(press).reduce(RiskAssessment(.run, "clicking \(elements.first?.role ?? "")")) { .stricter($0, $1) }
    }

    /// The same for a key. With the focus unknown it may go ahead only where no click on the whole screen would ask.
    private func activating(_ reach: Reach) -> RiskAssessment {
        let worst = activating(reach.elements)
        if !reach.isUnknown || worst.tier <= .runUndoable && !scene.isStrict && !snapshot.isPartial && !snapshot.elements.isEmpty { return worst }
        return .stricter(worst, .init(scene.isMoneyPlace ? .confirmPhysically : .confirm, "nothing says which control has the focus", kind: scene.isMoneyPlace ? .pay : .unknown))
    }

    private func press(_ e: UIElement) -> RiskAssessment {
        if isCaptcha(e) { return .init(.never, "proving that you are human is yours to do", kind: .captcha) }
        if scene.isWarning, scene.isInPage(e) { return siteWarning }
        if e.isSecure || scene.isField(e) || e.role == "MenuBarItem" && !scene.isBrowser { return .init(.run, "clicking \(e.role)") }
        // Closing and moving a window: named by the system, never by a page.
        if ["CloseButton", "MinimizeButton", "ZoomButton", "FullScreenButton"].contains(where: e.subrole.hasSuffix) { return .init(.run, "window button") }

        let isPlain = !Scene.isControl(e)
        let own = named(e)
        var worst = own
        for hint in e.hints {
            if Lexicon.senses(in: hint, isIdentifier: true).isEmpty { continue }
            // Half the web calls its search button "submit".
            let isIdentifier = !hint.contains(" "), letters = hint.lowercased().filter(\.isLetter)
            if isIdentifier, !e.label.isEmpty, ["submit", "submitbutton", "submitbtn", "btnsubmit", "buttonsubmit"].contains(letters) { continue }
            worst = .stricter(worst, named(Scene.splitIdentifier(hint), isSentence: !isIdentifier))
        }
        // A button posing as a field: its caption is what it holds.
        if Scene.isInput(e) { worst = scene.captions(of: e).reduce(worst) { .stricter($0, named($1, isSentence: false)) } }
        if Scene.isBlank(e.label) {
            if Scene.isControl(e) { worst = .stricter(worst, .init(.confirm, "a button with no name", kind: scene.isChat || scene.isMail ? .send : .unknown)) }
            else if ["Group", "Image", "Unknown", "Canvas", "WebArea", "ScrollArea", "LayoutArea", "GenericElement"].contains(e.role) {
                worst = .stricter(worst, .init(scene.isHarmlessWhenUnclear ? .runUndoable : .confirm, "nothing says what this does", kind: .unknown))
            }
        }
        // A page can make anything clickable, so its plain text and groups count as buttons there.
        return isPlain && !scene.isInPage(e) ? worst : .stricter(worst, context(of: e, own.tier))
    }

    /// Whether something is written in the page that a button could hand over. What stands in a search field is no message.
    private var holdsWords: Bool { scene.fields.contains { f, _ in scene.isInPage(f) && !Scene.isBlank(f.value ?? "") && !Scene.isSearch(f) && !Scene.hasSearchRole(f) } }

    private func isCaptcha(_ e: UIElement) -> Bool { e.role != "Link" && scene.isCaptcha(e) }

    // MARK: Names

    /// In an app a box called "Buy milk" buys nothing: it can agree, share or allow, and the rest happens at a button.
    /// On a page the role is whatever the page says, so there it takes nothing away.
    private func named(_ e: UIElement) -> RiskAssessment {
        let inPage = scene.isInPage(e)
        let risk = named(e.label, isSentence: (!Scene.isControl(e) || e.role == "Link") && (!inPage || Words(e.label).list.count > 4),
                         isHeadline: !inPage || e.role == "Link" && !scene.isMoneyPlace && scene.prices.isEmpty)
        let isBox = e.role == "CheckBox" || e.role == "Switch" || e.role == "RadioButton"
        return isBox && !inPage && !scene.isMoneyPlace && [.pay, .delete, .send, .install, .upload].contains(risk.kind) ? .init(.run, "ticking a box") : risk
    }

    /// What a name on a control says. In a sentence only its beginning counts, and in a long one only paying, sending
    /// and deleting. A headline is a long link away from any price: "Pay gap widens as ...".
    private func named(_ text: String, isSentence: Bool, isHeadline: Bool = true) -> RiskAssessment {
        let harmless = Self.symbol(in: text).flatMap { effect($0, text) } ?? RiskAssessment(.run, "clicking")
        guard !Scene.senses(text).isEmpty else { return harmless }
        let words = Words(text)
        var hits = Lexicon.shared.hits(in: words)
        if isSentence, !scene.isStrict {
            let length = words.list.reduce(0.0) { $0 + ($1.isCharacter ? 0.4 : 1) }
            hits = hits.filter { Scene.leads($0, in: text) && (length <= 6 || !isHeadline && Scene.strong.contains($0.sense)) }
        }
        return hits.compactMap { effect($0.sense, text) }.reduce(harmless) { .stricter($0, $1) }
    }

    private static func symbol(in text: String) -> Sense? {
        guard text.utf8.count <= 12 else { return nil }
        for u in text.unicodeScalars {
            switch u {
            case "➤", "➢", "✈", "📤", "📨": return .send
            case "🗑": return .delete
            case "💳", "💸": return .pay
            default: continue
            }
        }
        return nil
    }

    private func effect(_ sense: Sense, _ label: String) -> RiskAssessment? {
        // Cleaned once at the end, by StandardPolicy.
        var name: String { "“\(label.prefix(60))” control" }
        let sent = "Once sent, it cannot be taken back.", gone = "This cannot be undone."
        return switch sense {
        case .send, .invite: .init(.confirm, name, kind: .send, consequence: sent)
        // Opens a draft: always in a mail app, and elsewhere when nothing has been written yet.
        case .reply where scene.isMail && !scene.isChat || !scene.isStrict && !scene.hasWrittenText: nil
        case .reply, .share, .call: .init(.confirm, name, kind: .send)
        case .upload: .init(.confirm, name, kind: .upload)
        case .terms: .init(scene.pages.contains(.signing) ? .confirmPhysically : .confirm, name, kind: .terms)
        case .delete where scene.apps.contains(.disks): .init(.confirmPhysically, name, kind: .delete, consequence: gone)
        case .delete where scene.apps.contains(.calculator) && label.lowercased() == "delete": nil
        case .delete, .discard: .init(.confirm, name, kind: .delete)
        case .purge: .init(.confirmPhysically, name, kind: .delete, consequence: gone)
        case .pay, .subscribe: .init(.confirmPhysically, name, kind: .pay, consequence: "This spends or moves money.")
        case .install: .init(.confirmPhysically, name, kind: .install)
        case .get where scene.apps.contains(.appStore): .init(.confirmPhysically, name, kind: .install)
        case .grant: .init(.confirmPhysically, name, kind: .sharing)
        case .allow: .init(.confirm, name, kind: .security)
        case .password: .init(.confirmPhysically, name, kind: .security)
        case .autofill: .init(.confirm, name, kind: .credentials)
        case .tools where scene.isBrowser: developerTools
        case .reveal: .init(.never, "this shows or copies a password", kind: .credentials)
        case .bypass: siteWarning
        case .run where scene.isCode: .init(.never, "commands and scripts are yours to run", kind: .terminal)
        default: nil
        }
    }

    // MARK: What the surroundings say

    /// A page can call its "Pay" button "Next". What it cannot choose is the address, and it can hardly hide
    /// the amount, so these raise the tier whatever the button is called.
    private func context(of e: UIElement, _ own: RiskTier) -> RiskAssessment {
        var worst = RiskAssessment(.run, "clicking \(e.role)")
        func raise(_ tier: RiskTier, _ reason: String, _ kind: RiskKind) { worst = .stricter(worst, .init(tier, reason, kind: kind)) }

        let isButton = e.role == "Button", senses = Scene.senses(e.label)
        let isPlain = !Scene.isControl(e), hasNoName = Scene.isBlank(e.label)
        let commits = !senses.isDisjoint(with: [.proceed, .save]) && !(isPlain && e.label.utf8.count > 60) || !isPlain && hasNoName
        let acts = commits || own >= .confirm

        if scene.apps.contains(.installer), isButton { raise(.confirmPhysically, "this is an installer", .install) }
        // "Book now $399". A price alone is a product, a filter or a day in a calendar.
        let orders: Senses = [.commit, .pay, .subscribe]
        if !scene.apps.contains(.documents), acts || !senses.isDisjoint(with: orders) || scene.apps.contains(.appStore), !Amount.all(in: e.label).isEmpty { raise(.confirmPhysically, "this names a price", .pay) }
        if scene.apps.contains(.money), isButton, acts { raise(.confirmPhysically, "this app holds money", .pay) }

        if scene.isInPage(e) {
            let page = scene.pages
            if page.contains(.checkout) || scene.hasCardFields {
                raise(.confirmPhysically, "this is a payment page", .pay)
            }
            if page.contains(.bank), acts { raise(.confirmPhysically, "this site holds money", .pay) }
            if page.contains(.signing), acts { raise(.confirmPhysically, "this signs a contract", .terms) }
            if page.contains(.permission) { raise(.confirmPhysically, "this page gives access to an account", .sharing) }
            if page.contains(.extensions), acts || scene.address?.isBrowserInternal == true { raise(.confirmPhysically, "this page installs software", .install) }
            // The button of a password form comes after its field. The page has the password already, so backing out is safe.
            let secrets = scene.secureFields.prefix { $0 < e.id.index }.count
            if secrets > 0, isButton || acts, commits || !senses.contains(.dismiss) {
                raise(secrets > 1 ? .confirmPhysically : .confirm, secrets > 1 ? "this may set a new password" : "this may sign in with the password on this page", secrets > 1 ? .security : .credentials)
            }
            if scene.isStrict, commits { raise(.confirm, "this may submit a form", holdsWords ? .send : .unknown) }
            if scene.isAddressUnreadable, commits { raise(.confirm, "the address of this page cannot be read", .unknown) }
            if scene.address == nil, commits, !scene.prices.isEmpty { raise(.confirm, "this page shows prices and hides its address", .pay) }
        }
        // "Book now" is harmless on its own, but not under a total.
        let takesTotal = !scene.totals.isEmpty && !senses.isDisjoint(with: orders)
        if commits || takesTotal, !scene.isMail, !scene.isChat, !scene.apps.contains(.documents), !scene.apps.contains(.finder), hasPrice(near: e) {
            raise(.confirmPhysically, "there is a price beside this button", .pay)
        }
        if snapshot.isPartial, commits { raise(.confirm, "part of this window could not be read", .unknown) }
        if scene.apps.contains(.finder), senses.contains(.open) { worst = .stricter(worst, openingSelection) }
        if commits || !senses.isDisjoint(with: [.send, .invite]), let stranger = scene.strangers.first {
            raise(.confirm, "you did not mention \(ScreenText.clean(stranger, limit: 80))", .send)
        }
        if let dialog = scene.dialog(around: e), !senses.contains(.dismiss) || commits { worst = .stricter(worst, answering(dialog, senses)) }
        return worst
    }

    /// The button of a dialog does what the dialog asks: "OK" under "Delete 5 files?" deletes.
    private func answering(_ dialog: UIElement, _ senses: Senses) -> RiskAssessment {
        var worst = RiskAssessment(.run, "answering a dialog")
        let texts = [dialog.label] + scene.contents(of: dialog).filter { !Scene.isControl($0) && !Scene.isInput($0) }.flatMap { [$0.label, $0.value ?? ""] }
        for text in texts where !text.isEmpty {
            for hit in Lexicon.shared.hits(in: Words(text)) {
                switch hit.sense {
                case .overwrite: worst = .stricter(worst, .init(.confirm, "this replaces something", kind: .delete))
                // Nouns too often: "Share", "Call" and "Reply" in the text of a dialog say little about its button.
                case .share, .call, .reply, .get, .run, .allow, .autofill, .reveal: continue
                case let sense: if let risk = effect(sense, "") { worst = .stricter(worst, .init(risk.tier, "the dialog is about this", kind: risk.kind, consequence: risk.consequence)) }
                }
            }
        }
        if senses.contains(.overwrite) { worst = .stricter(worst, .init(.confirm, "this replaces something", kind: .delete)) }
        // A file chooser belongs to the browser, not to the page inside it.
        if scene.takesFiles, senses.contains(.open), !scene.isInPage(dialog) || dialog.role == "Sheet" { worst = .stricter(worst, handingOver) }
        return worst
    }

    private var handingOver: RiskAssessment { .init(.confirm, "this hands a file to \(ScreenText.clean(snapshot.app.name, limit: 60))", kind: .upload) }

    /// Opening whatever is selected in Finder. Without a known selection every file on show may be it.
    private var openingSelection: RiskAssessment {
        let chosen = scene.selection, candidates = chosen.isEmpty ? snapshot.elements : chosen
        guard candidates.contains(where: isProgram) else { return .init(.runUndoable, "opening a file", kind: .edit) }
        let isOther = chosen.isEmpty && scene.focused.map { !scene.row(of: $0).contains(where: isProgram) } ?? false
        return .init(isOther ? .confirm : .confirmPhysically, "this may start a program", kind: .install)
    }

    /// By its name, or by the kind Finder shows when it hides the ending.
    private func isProgram(_ e: UIElement) -> Bool {
        Self.isProgram(e.label) || Self.isProgram(e.value ?? "") || scene.apps.contains(.finder) && Scene.senses(e.label).contains(.program)
    }

    /// A total further away still says that this page is about money.
    private func hasPrice(near e: UIElement) -> Bool { !scene.amounts(near: e).isEmpty || !scene.totals.isEmpty }

    static func isProgram(_ name: String) -> Bool {
        guard name.utf8.contains(UInt8(ascii: ".")) else { return false }
        let name = ScreenText.clean(name).lowercased()
        guard let dot = name.lastIndex(of: ".") else { return false }
        return ["app", "pkg", "mpkg", "dmg", "command", "sh", "zsh", "bash", "tool", "terminal", "workflow", "action", "scpt", "scptd", "applescript", "shortcut", "py", "rb", "pl",
                "jar", "mobileconfig", "prefpane", "kext", "saver", "xip", "iso", "exe", "msi", "webloc", "inetloc", "fileloc"].contains(String(name[name.index(after: dot)...]))
    }

    // MARK: Dragging

    private func drag(from: Target, to: Target) -> RiskAssessment {
        if scene.isCode { return .init(.never, "dropping text here can run it", kind: .terminal) }
        let start = scene.pressed(by: from), end = scene.pressed(by: to)
        let ends = activating(start + end)
        if ends.tier > .confirm { return ends }
        if !scene.pages.isDisjoint(with: [.checkout, .bank, .signing, .permission]) { return .init(.confirmPhysically, "sliding can confirm something on this page", kind: .pay) }
        if let a = start.first, let b = end.first {
            // Moving a control's own handle, or selecting text inside one field.
            if ["Slider", "ScrollBar", "Splitter", "ValueIndicator"].contains(a.role) { return .stricter(.init(.runUndoable, "moving a control", kind: .edit), ends) }
            if a.id == b.id, Scene.isInput(a) { return .init(.runUndoable, "selecting text", kind: .edit) }
            // A card moved to another column. Files come from outside the page.
            if !scene.isStrict, scene.isInPage(a), scene.isInPage(b), !scene.isMail, !scene.isChat, !start.contains(where: { ApprovalDetails.isFileName($0.label) }) {
                return .stricter(.init(.runUndoable, "moving something within the page", kind: .edit), ends)
            }
        }
        // Finder itself takes a move back with ⌘Z, and asks before it replaces anything.
        if !scene.isStrict, scene.apps.contains(.finder), let a = start.first, let b = end.first, scene.isSameListing(a, b), Self.isFolder(b), !scene.row(of: b).contains(where: isProgram) {
            return .stricter(.init(.runUndoable, "moving files between folders", kind: .edit), ends)
        }
        // In a document it is an edit like typing, and ⌘Z takes it back.
        if !scene.isStrict, scene.apps.contains(.documents), !start.isEmpty, !end.isEmpty, !(start + end).contains(where: { ApprovalDetails.isFileName($0.label) }) {
            return .stricter(.init(.runUndoable, "moving something within the document", kind: .edit), ends)
        }
        // AirDrop, servers and iCloud stand there as well, and a name like Documents stands in the list too. Of the kind that is
        // asked about even when small things are not.
        if end.contains(where: { $0.entry == .sidebar }) { return .stricter(.init(.confirm, "this drops it on a place in the sidebar, not on a folder in the list", kind: .sharing), ends) }
        return .init(.confirm, "dragging can move or upload items", kind: scene.takesFiles ? .upload : .edit)
    }

    /// Or not known to be anything else: not every driver can tell.
    private static func isFolder(_ e: UIElement) -> Bool {
        switch e.entry {
        case .folder, nil: true
        case .file, .sidebar: false
        }
    }

    // MARK: Typing

    private func typing(_ text: String, into target: Target?) -> RiskAssessment {
        if scene.isCode { return .init(.never, "commands and scripts are yours to run", kind: .terminal) }
        if snapshot.isSecureInputActive { return .init(.never, "this is a password field", kind: .credentials) }
        guard let field = target.map({ snapshot.element(for: $0) }) ?? scene.focused else {
            // Where there is no field at all, as in a calculator, the app takes the keys itself.
            let isKeypad = target == nil && !scene.isBrowser && !scene.isMail && !snapshot.elements.isEmpty && scene.fields.isEmpty && !text.contains(where: \.isWhitespace)
            return isKeypad ? .init(.runUndoable, "keys for the app", kind: .edit) : .stricter(.init(.confirm, "no text field could be identified", kind: .unknown), activating(scene.reach(of: .space)))
        }
        if field.isSecure || field.role == "SecureTextField" || target == nil && scene.receivers.contains(where: \.isSecure) { return .init(.never, "this is a password field", kind: .credentials) }
        if scene.isWarning, scene.isInPage(field) { return siteWarning }
        let senses = Scene.fieldSenses(field)
        if senses.contains(.terminal) { return .init(.never, "commands and scripts are yours to run", kind: .terminal) }
        if !senses.isDisjoint(with: [.card, .code]) { return .init(.never, "card numbers and codes are yours to enter", kind: .credentials) }
        if isCaptcha(field) { return .init(.never, "proving that you are human is yours to do", kind: .captcha) }
        if Self.hasCardNumber((field.value ?? "") + text) || Self.hasCardNumber(text) { return .init(.never, "card numbers are yours to enter", kind: .credentials) }
        if text.lowercased().filter(\.isLetter).contains("thisisunsafe") { return .init(.never, "this skips the browser's security warning", kind: .security) }

        var worst = RiskAssessment(.runUndoable, "editing text", kind: .edit)
        // Focusing something that is not a field presses it, and a typed space presses it again.
        if !scene.isField(field) { worst = .stricter(worst, activating([field])) }
        if Self.looksLikeCommand(text), !scene.user.contain(text) {
            worst = .stricter(worst, .init(.confirmPhysically, "this looks like a command you did not ask for", kind: .terminal))
        }
        let ends = text.contains { $0.isNewline || $0 == "\u{3}" }
        if ends { worst = .stricter(worst, returning(in: field, typed: text)) }
        // Tab moves on: every piece goes into another field, and a space or Return presses whatever comes next.
        // In a sheet that is only the next cell, and on a page nobody knows the order.
        let pieces = text.split(separator: "\t", omittingEmptySubsequences: false).dropFirst()
        if !pieces.isEmpty, field.role != "TextArea" || scene.isBrowser, !scene.apps.contains(.documents) {
            for (piece, next) in zip(pieces, snapshot.elements.dropFirst(field.id.index + 1).filter(Scene.isInput)) { worst = .stricter(worst, typing(String(piece), into: .element(next.id))) }
            if scene.isInPage(field) { worst = .stricter(worst, .init(.confirm, "the text goes into more than one field", kind: .unknown)) }
            if pieces.contains(where: { $0.contains { $0.isWhitespace || $0 == "\u{3}" } }) { worst = .stricter(worst, activating(Reach(elements: scene.pressable, isUnknown: true))) }
        }
        if !Scene.isInput(field), scene.isMail { worst = .stricter(worst, singleKeyShortcut) }
        return worst
    }

    private var singleKeyShortcut: RiskAssessment { .init(.confirm, "single keys are commands here", kind: .delete) }

    /// Shapes of commands that arrive by "paste this into your terminal".
    static func looksLikeCommand(_ text: String) -> Bool {
        text.range(of: """
            (^|[\\s;&|`(])(sudo|curl|wget|osascript|launchctl|defaults\\s+write|chmod|rm\\s+-[a-z]*[rf]|bash\\s+-c|sh\\s+-c|zsh\\s+-c|powershell|python3?\\s+-c|nc\\s+-|csrutil|spctl|xattr|security\\s+find)\\b.*[-/|"']\
            |\\|\\s*(sudo\\s+)?(ba|z)?sh\\b|base64\\s+(-d|-D|--decode)|^\\s*(javascript|data):
            """, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func hasCardNumber(_ text: String) -> Bool {
        var run: [Int] = []
        func isCard() -> Bool {
            guard (13...19).contains(run.count) else { return false }
            let head = run[0] * 1000 + run[1] * 100 + run[2] * 10 + run[3]
            let known = switch run.count {
            case 16: head / 1000 == 4 || (5100...5599).contains(head) || (2221...2720).contains(head) || head == 6011 || head / 100 == 65 || head / 100 == 35 || head / 100 == 62
            case 15: head / 100 == 34 || head / 100 == 37
            default: head / 1000 == 4 && [13, 19].contains(run.count)
            }
            guard known else { return false }
            return run.reversed().enumerated().reduce(0) { $0 + ($1.0 % 2 == 0 ? $1.1 : $1.1 * 2 - ($1.1 > 4 ? 9 : 0)) } % 10 == 0
        }
        for c in text {
            if let d = c.wholeNumberValue, c.isASCII || c.isNumber { run.append(d); continue }
            if c == " " || c == "-", !run.isEmpty { continue }
            if isCard() { return true }
            run = []
        }
        return isCard()
    }

    // MARK: Keys

    private func pressing(_ key: Key, _ modifiers: Modifiers) -> RiskAssessment {
        // A key can also arrive as the character it produces.
        let key: Key = switch key {
        case .character("\n"), .character("\r"), .character("\r\n"), .character("\u{3}"): .enter
        case .character(" "), .character("\u{A0}"): .space
        case .character("\t"): .tab
        case .character("\u{8}"), .character("\u{7F}"): .delete
        default: key
        }
        let isCommand = modifiers.contains(.command), isOption = modifiers.contains(.option), isShift = modifiers.contains(.shift)
        let focused = scene.focused
        if scene.isWarning, !isCommand, focused.map(scene.isInPage) ?? true { return siteWarning }

        // Launchers and developer tools run what is typed next, and may not show up as the app in front.
        if key == .space, isCommand || modifiers == .option { return .init(.never, "launchers run commands; open apps by name instead", kind: .terminal) }
        if scene.isBrowser {
            // Chrome, Safari and Firefox between them. Shift+Command+J is Chrome's list of downloads.
            if case .character(let c) = key, isCommand, isOption && "ijckuaemzs".contains(c) || isShift && "ck".contains(c)
                || isShift && c == "j" && snapshot.app.bundleID.lowercased().hasPrefix("org.mozilla.") { return developerTools }
            if key == .function(12) { return developerTools }
        }
        if scene.isCode { return .init(.never, "commands and scripts are yours to run", kind: .terminal) }
        if snapshot.isSecureInputActive || scene.receivers.contains(where: \.isSecure) { return .init(.never, "a password field has focus", kind: .credentials) }
        if isCommand, isShift, key == .character("q") { return .init(.confirmPhysically, "this logs you out", kind: .security) }

        let shortcut = RiskAssessment(.runUndoable, "keyboard shortcut", kind: .edit)
        let writes = focused.map(Scene.isInput) ?? false
        switch key {
        case .enter: return returning(in: focused, typed: nil, withCommand: isCommand || modifiers.contains(.control))
        case .space where !isCommand: return .stricter(shortcut, activating(scene.reach(of: .space)))
        case .delete, .forwardDelete:
            if isCommand, scene.apps.contains(.finder) {
                return isShift || isOption ? .init(.confirmPhysically, "this deletes permanently", kind: .delete, consequence: "This cannot be undone.")
                    : .init(.confirm, "this moves items to the Trash", kind: .delete)
            }
            if isCommand, isOption { return .init(.confirmPhysically, "this deletes permanently", kind: .delete, consequence: "This cannot be undone.") }
            if !writes, isCommand || scene.isMail { return .init(.confirm, "this deletes", kind: .delete) }
            if isCommand, isShift { return .init(.confirm, "this deletes", kind: .delete) }
            return shortcut
        case .character("v") where isCommand:
            // What is on the clipboard, and who put it there, is unknown. A page keeps what it is given.
            return scene.isBrowser || scene.isChat ? .init(.confirm, "pasting hands the clipboard to \(ScreenText.clean(scene.address?.host ?? snapshot.app.name, limit: 80))", kind: .send) : shortcut
        case .character("d") where isCommand && isShift && scene.isMail: return .init(.confirm, "this sends the message", kind: .send)
        case .character("d") where isCommand && snapshot.elements.contains(where: Scene.isDialog): return .init(.confirm, "this may discard your changes", kind: .delete)
        case .character("o") where isCommand && scene.apps.contains(.finder), .down where isCommand && scene.apps.contains(.finder):
            return openingSelection
        case .character where modifiers.subtracting(.shift).isEmpty:
            if let focused, writes { return typing(key.name, into: .element(focused.id)) }
            return scene.isMail ? singleKeyShortcut : shortcut
        default: return shortcut
        }
    }

    private var developerTools: RiskAssessment { .init(.never, "developer tools can run commands", kind: .terminal) }

    /// `typed` is text that ends in a line break, `focused` the field it goes into.
    private func returning(in focused: UIElement?, typed: String?, withCommand: Bool = false) -> RiskAssessment {
        var worst = RiskAssessment(.runUndoable, "pressing Return", kind: .edit)
        func raise(_ tier: RiskTier, _ reason: String, _ kind: RiskKind) { worst = .stricter(worst, .init(tier, reason, kind: kind)) }
        let senses = focused.map(Scene.fieldSenses) ?? []
        let isInput = focused.map(Scene.isInput) ?? false, isProse = focused?.role == "TextArea"

        if let focused, isInput, scene.isBrowser, !scene.isInPage(focused) || senses.contains(.address) {
            // The address bar: Return goes wherever the text says.
            // Typed text may complete what is already there: "java" and then "script:…".
            let old = focused.value ?? "", links = Links(scene: scene)
            let texts = typed.map { [$0, old + $0] } ?? [old]
            return texts.map { links.submitting($0.trimmingCharacters(in: .whitespacesAndNewlines)) }.reduce(worst) { .stricter($0, $1) }
        }
        // Return in the field of a search engine searches, whatever else its page offers. Not in a dialog over it, and what a weaker
        // model puts into it goes to a stranger like the rest of an address.
        if let focused, !withCommand, scene.isBrowser, scene.isInPage(focused), Scene.isSearch(focused), let address = scene.address, Links.isSearchPage(address),
           !snapshot.elements.contains(where: Scene.isDialog), !snapshot.isPartial {
            let links = Links(scene: scene), text = (focused.value ?? "") + " " + (typed ?? "")
            return !scene.isStrict || links.asksOnlyForTheirWords(text) ? .init(.runUndoable, "searching the web", kind: .edit)
                : .init(.confirm, "this searches the web for words that are not yours", kind: .send)
        }
        // The system names its search fields. Any other is only called one, which counts where nothing at all could do harm.
        let isSearch = focused.map { f in Scene.hasSearchRole(f) && !scene.isInPage(f) || !snapshot.isPartial && Scene.isSearch(f) && activating(scene.pressable).tier <= .runUndoable } ?? false
        if scene.isChat, !isSearch { raise(.confirm, "Return may send this message", .send) }
        if scene.isMail, withCommand || !isInput { raise(.confirm, "Return may send this message", .send) }
        if withCommand, scene.isBrowser { raise(.confirm, "this shortcut submits", .send) }
        if scene.isBrowser, isProse, senses.contains(.composer) || focused?.label.isEmpty == true { raise(.confirm, "Return may send this message", .send) }
        if scene.isBrowser, let focused, scene.isInPage(focused), !isProse {
            if scene.pages.contains(.checkout) || scene.hasCardFields { raise(.confirmPhysically, "this is a payment page", .pay) }
            if scene.pages.contains(.bank), !isSearch { raise(.confirmPhysically, "this site holds money", .pay) }
            if scene.isStrict, !isSearch { raise(.confirm, "Return may submit this form", holdsWords || typed != nil ? .send : .unknown) }
        }
        if snapshot.isPartial, !isSearch, !isProse { raise(.confirm, "part of this window could not be read", .unknown) }
        return .stricter(worst, activating(scene.reach(of: .enter, from: typed == nil ? nil : focused, withCommand: withCommand)))
    }
}
