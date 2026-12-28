import AppKit
import ApplicationServices
import OpenDiveCore

/// Drives the Mac: accessibility first, synthetic input when that is not possible. Seeing is done by
/// `Perception`; this decides how to act and proves the target is still there.
///
/// | | full access | scoped access (macOS 27.3) |
/// |---|---|---|
/// | press, set a value | accessibility | accessibility |
/// | text | accessibility in native fields and Safari's one-line fields, else keys to the app | the same |
/// | keys | to the app; the system's own shortcuts to the session | to the app |
/// | click, hover, drag | mouse events | refused |
/// | scroll | mouse events | page by page, through accessibility |
public actor MacDesktop: DesktopDriver {
    private let queue = DispatchSerialQueue(label: "control", qos: .userInteractive)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    nonisolated let input = InputPoster()
    private nonisolated let perception: Perception
    private nonisolated let moves = FileMoves()
    /// Files copied by us, and the clipboard's count then: anything copied since makes them worthless.
    private var copied: (files: FileDrag, count: Int)?
    private let access: @Sendable () -> ControlAccess
    /// Off only to compare with.
    private nonisolated let showsSigns: Bool

    /// `excluded` apps are never read, captured or controlled, in addition to those that hold secrets.
    public init(excluded: Set<String> = [], showsSigns: Bool = true, isSharp: Bool = false) { self.init(excluded: excluded, showsSigns: showsSigns, isSharp: isSharp) { Permissions.accessibility } }

    init(excluded: Set<String> = [], showsSigns: Bool = true, isSharp: Bool = false, access: @escaping @Sendable () -> ControlAccess) {
        self.access = access
        self.showsSigns = showsSigns
        perception = Perception(excluded: excluded, isSharp: isSharp)
    }

    /// How many of the last looks (fifty at most, since the app was started) brought a picture. The model is blind without one.
    public nonisolated func lookRecord() async -> (seen: Int, of: Int) { await perception.lookRecord }

    /// Outside the actor on purpose: it must work while an accessibility call is stuck.
    public nonisolated func releaseAll() async {
        input.releaseAll()
        perception.release()
    }

    public nonisolated func observe(_ detail: ObservationDetail) async throws -> Snapshot {
        var snapshot = try await perception.observe(detail)
        snapshot.moves = moves.all
        // Models that chose files went on to copy, open the folder, paste and go back: four steps for one, and four more screens to pay for.
        // In columns the folders on the way are chosen as well, so every chosen file is looked at.
        let places = detail == .elements ? [] : snapshot.elements.compactMap { e -> String? in
            guard e.isSelected, !e.isFocused, case .file(let place)? = e.entry else { return nil }
            return place
        }
        if snapshot.elements.contains(where: { e in !e.isSelected && places.contains { e.entry == .folder(in: $0) } }) {
            snapshot.notes.append("Dragging one selected file onto a folder in this list moves all selected files there in one step.")
        }
        return snapshot
    }
    public nonisolated func fingerprint() async throws -> Fingerprint? { try await perception.fingerprint() }
    public nonisolated func signs(in snapshot: Snapshot) async -> SignSheet? { showsSigns ? await perception.signs(in: snapshot) : nil }
    public nonisolated func apply(_ preferences: Preferences) async {
        input.pace.withLock { $0 = preferences.pace }
        perception.apply(preferences)
    }

    /// Single windows the person does not want seen, by window number.
    public nonisolated func exclude(windows: Set<UInt32>) async { await perception.exclude(windows: windows) }

    public func approach(_ place: Rect<ScreenSpace>) async throws { try await input.arrive(at: CGPoint(x: place.center.x, y: place.center.y)) }

    public func perform(_ action: Action, in snapshot: Snapshot) async throws {
        try Task.checkCancellation()
        try await input.inRound {
            switch action {
            case .wait(let ms): try await Task.sleep(for: .milliseconds(min(max(ms, 0), 10_000)))
            case .openApp(let name): try await open(name)
            case .openURL(let url): try await open(url)
            default: try await act(action, in: snapshot, access: access())
            }
        }
    }

    private func act(_ action: Action, in snapshot: Snapshot, access: ControlAccess) async throws {
        guard access != .none else { throw DriverError.permissionLost("Accessibility") }
        guard !isOffLimits(snapshot.app) else { throw DriverError.unsupported("\(snapshot.app.name) is yours to handle") }
        if access != .full { try TargetCheck.refuseUnlessAllowed(snapshot.app) }
        /// Mouse events need the whole session.
        func needFullAccess(_ what: String) throws {
            guard access == .full else { throw DriverError.unsupported("\(what) needs access to all apps; use an element that can be pressed, or the keyboard") }
        }

        switch action {
        case .click(let target, let button, let count, let modifiers):
            let check = try await self.check(target, in: snapshot, access)
            let isPlain = count == 1 && modifiers.isEmpty
            let isElement = if case .element = target { true } else { false }
            if isPlain, button == .left, access == .full, let submenu = check.submenu {
                // Pressing an entry that leads to a submenu closes everything in some apps. Resting the pointer there opens it.
                try await input.move(to: point(check), check: check.readyToClick)
                _ = try await wait { (AXTree.frame(of: submenu)?.size.isEmpty ?? true) ? nil : true }
                return
            }
            // A press on an icon does nothing that can be relied on.
            let file = access == .full ? snapshot.file(at: target) : nil
            // An entry of a menu is pressed also when the model gave a point: Chrome closes the menu of a page on a real click and chooses nothing.
            if isPlain, file == nil, isElement || access != .full || check.role == "MenuItem" && button == .left, try self.press(check, button) { return }
            if isPlain, access != .full, button == .left, Self.textRoles.contains(check.role) {
                _ = try await focus(check, atEnd: isElement)
                return
            }
            // A click on one of several chosen files lets go of the others late, and now and then not at all. On the only one it renames it.
            var chosen: AXUIElement?
            if let file, isPlain, button == .left {
                let ref = try await perception.handle(file.id).ref
                chosen = ref
                if FileDrag.isChosen(ref) {
                    try check.readyToPress()
                    if try FileDrag.choose(ref, by: input) {
                        guard try await FileDrag.isAlone(ref) else { throw DriverError.partlyDone("other files are still chosen as well") }
                        return
                    }
                }
            }
            try needFullAccess("a real click")
            try await input.click(at: point(check), button: CGMouseButton(button), count: count, flags: CGEventFlags(modifiers), check: check.readyToClick)
            if let chosen, try await !FileDrag.isAlone(chosen) { throw DriverError.partlyDone("other files are still chosen as well") }
        case .hover(let target):
            try needFullAccess("hovering")
            let check = try await self.check(target, in: snapshot, access)
            try await input.move(to: point(check), check: check.readyToClick)
        case .drag(let from, let to):
            try needFullAccess("dragging")
            let a = try await self.check(from, in: snapshot, access), b = try await self.check(to, in: snapshot, access)
            let files = try await FileDrag(from: from, to: to, in: snapshot) { [perception] in try await perception.handle($0).ref }
            if let files { moves.willMove(files.items) }
            try await input.drag(from: point(a), to: point(b), onControl: Self.controlRoles.contains(a.role), lift: {
                try a.readyToClick()
                try b.unchanged(inPlace: true)
                try files?.isExactlyChosen()
            }, along: a.inFront, drop: b.readyToClick)
            try await files?.arrive { Perception.front().map { $0.processID != snapshot.app.processID || $0.windowID != snapshot.app.windowID } ?? true }
        case .scroll(let target, let dx, let dy):
            var check = try await self.check(target, in: snapshot, access)
            if case .element(let id) = target, let e = snapshot.element(id), let part = snapshot.scrollPlace(e), !part.size.isEmpty {
                // Not every look has a picture that says how large the screen is.
                check.point = (WindowServer.display(showing: part).flatMap { part.intersection($0.frame) } ?? part).center
            }
            if access == .full { try await input.scroll(at: point(check), dx: dx, dy: dy, check: check.readyToScroll) } else { try scrollPages(check, dx: dx, dy: dy) }
        case .type(let text, let target): try await type(text, into: target, in: snapshot, access)
        case .setValue(let id, let text): try await set(id, to: text, in: snapshot, access)
        case .key(let key, let modifiers):
            let isInFinder = snapshot.app.bundleID == Finder.bundleID, pasted = isInFinder && key == .character("v") && modifiers == [.command, .option] ? copied : nil
            let files = pasted.flatMap { $0.count == NSPasteboard.general.changeCount ? $0.files : nil }
            var copying: FileDrag?
            if isInFinder, key == .character("c"), modifiers == .command,
               let last = snapshot.elements.last(where: { $0.isSelected && $0.role != "Row" && $0.entry != nil && $0.entry != .sidebar }) {
                // The last one, because the folders on the way to a column are chosen as well.
                copying = try await FileDrag(copying: perception.handle(last.id).ref)
            }
            let count = NSPasteboard.general.changeCount
            if let files { moves.willMove(files.items) }
            let check = try await focused(in: snapshot, access)
            // Finder now and then ignores a shortcut sent to it as a key, such as ⇧⌘N or ⌥⌘V in a folder that has just been opened
            // (why is not known; waiting does not help). Pressing the entry of the menu that has this shortcut always worked.
            if isInFinder, modifiers.contains(.command), case .character(let c) = key, let entry = Self.menuEntry(for: c, modifiers, of: snapshot.app) {
                try check.readyToType()
                try TargetCheck.refuse(input.effect { AXUIElementPerformAction(entry, "AXPress" as CFString) }, check.app)
            } else { try await press(key, modifiers, check: check, access) }
            try await Task.sleep(for: Self.keysAreRead)
            if let copying, try await wait({ NSPasteboard.general.changeCount != count ? true : nil }) != nil { copied = (copying, NSPasteboard.general.changeCount) }
            if let files {
                copied = nil
                try await files.arrive { Perception.front().map { $0.processID != snapshot.app.processID || $0.windowID != snapshot.app.windowID } ?? true }
            }
        case .openApp, .openURL, .wait: break // handled above
        }
    }

    /// The policy refuses these too. The driver does not rely on that.
    nonisolated func isOffLimits(_ app: AppInfo) -> Bool { perception.isOffLimits(app) || Places.isProtected(app.bundleID) }

    // MARK: Targets

    private func check(_ target: Target, in snapshot: Snapshot, _ access: ControlAccess) async throws -> TargetCheck {
        var check = TargetCheck(app: snapshot.app, mustBeInFront: access == .full)
        let element: UIElement?, isPoint: Bool
        switch target {
        case .element(let id):
            guard let e = snapshot.element(id) else { throw DriverError.staleElement(id) }
            (element, isPoint) = (e, false)
            // The name in a row: beside it a drag draws a frame around rows, and moves none.
            let place = snapshot.name(inRow: e) ?? e
            check.point = place.frame.flatMap { $0.size.isEmpty ? nil : $0.center }
        case .point(let p):
            (element, isPoint) = (snapshot.element(at: p), true)
            check.point = p
            // Something the snapshot did not list may have appeared there, and then nobody has judged it.
            if access == .full, let there = AXTree.live(at: p), there.isSecure || Self.controlRoles.contains(there.role),
               !snapshot.elements.contains(where: { $0.role == there.role && $0.label == there.label }) {
                throw DriverError.targetChanged("a new \(there.role) is there")
            }
        }
        guard let element else { return check }
        guard !element.isSecure else { throw DriverError.secureInputActive }
        let proof = snapshot.proof(of: element, byPoint: isPoint).brief
        for fact in proof.facts { check.handles[fact.id] = try await perception.handle(fact.id).ref }
        check.proof = proof
        return check
    }

    private func point(_ check: TargetCheck) throws -> CGPoint {
        guard let p = check.point else { throw DriverError.noSuchTarget }
        return CGPoint(x: p.x, y: p.y)
    }

    /// What has the keyboard focus, which must be what had it in the snapshot.
    private func focused(in snapshot: Snapshot, _ access: ControlAccess) async throws -> TargetCheck {
        var expected: AXUIElement?
        if let e = snapshot.elements.first(where: \.isFocused) { expected = try await perception.handle(e.id).ref } else { expected = await perception.focus(of: snapshot.generation)?.ref }
        let now = TargetCheck.focused(in: snapshot.app, mustBeInFront: access == .full)
        // The very same element: another field may have the same name. And none is not the same as a new one.
        guard expected.map({ e in now.element.map { TargetCheck.isSame($0, e) } ?? false }) ?? (now.element == nil) else {
            throw DriverError.targetChanged("the focus moved to \(now.role.isEmpty ? "nothing" : "a \(now.role)")")
        }
        guard now.proof?.target.look.isSecure != true else { throw DriverError.secureInputActive }
        return now
    }

    // MARK: Pressing

    /// False when the element has no such action, so that a real click can be used instead. Never both.
    private func press(_ check: TargetCheck, _ button: MouseButton) throws -> Bool {
        let action = button == .left ? "AXPress" : "AXShowMenu"
        // With full access a real right click is what the app expects.
        guard let element = check.element, button == .left || button == .right && !check.mustBeInFront else { return false }
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success, (names as? [String])?.contains(action) == true else { return false }
        try check.readyToPress()
        let error = try input.effect { AXUIElementPerformAction(element, action as CFString) }
        switch error {
        case .success, .cannotComplete: return true
        case .actionUnsupported, .notImplemented: return false
        default:
            try TargetCheck.refuse(error, check.app)
            throw DriverError.partlyDone("the press failed and may have done something")
        }
    }

    /// By its shortcut and not its words, which are in the person's language. Nil when it cannot be used now.
    private static func menuEntry(for key: Character, _ modifiers: Modifiers, of app: AppInfo) -> AXUIElement? {
        func children(_ e: AXUIElement) -> [AXUIElement] { AXTree.copy(e, "AXChildren") as? [AXUIElement] ?? [] }
        guard let bar = AXTree.element(AXUIElementCreateApplication(app.processID), "AXMenuBar") else { return nil }
        // As accessibility counts them: 0 is ⌘ alone.
        let wanted = (modifiers.contains(.shift) ? 1 : 0) + (modifiers.contains(.option) ? 2 : 0) + (modifiers.contains(.control) ? 4 : 0)
        for menu in children(bar).flatMap(children) {
            for entry in children(menu) where (AXTree.copy(entry, "AXMenuItemCmdChar") as? String)?.lowercased() == key.lowercased() && AXTree.copy(entry, "AXMenuItemCmdModifiers") as? Int == wanted {
                return AXTree.copy(entry, "AXEnabled") as? Bool == true ? entry : nil
            }
        }
        return nil
    }

    private func press(_ key: Key, _ modifiers: Modifiers, check: TargetCheck, _ access: ControlAccess) async throws {
        // The switcher waits for ⌘ to be let go, and which app comes next is anyone's guess.
        guard key != .tab || !modifiers.contains(.command) else { throw DriverError.unsupported("open the app by name instead of switching with the keyboard") }
        guard let stroke = await KeyboardLayout.stroke(for: key, modifiers: modifiers) else {
            guard case .character(let c) = key, modifiers.isEmpty else { throw DriverError.unsupported("this keyboard has no key for \(key.name)") }
            return try input.text(String(c), to: .process(check.app.processID), check: check.readyToType)
        }
        let isGlobal = access == .full ? await KeyboardLayout.isSystemShortcut(stroke) : false
        try input.key(stroke, to: isGlobal ? .session : .process(check.app.processID), check: check.readyToType)
    }

    // MARK: Text

    /// The ways a field takes text, from the most exact to the least.
    private enum Entry {
        /// At the caret, through accessibility: not auto-corrected, only ever into that field, done when the call returns.
        case insertion
        /// The whole value anew, around what was there. For Safari's engine, which corrects typed text and ignores insertion.
        case value(before: String, after: String)
        /// Key events, as from a keyboard. The app may correct them as it would a person's.
        case keys
    }

    /// `atEnd` when we gave the field the focus: the click that did so left the caret in the middle.
    private static func entry(for check: TargetCheck, atEnd: Bool = false) -> Entry {
        guard let field = check.element else { return .keys }
        guard field.isInWebPage else {
            // The address bar of Chrome shows a text put in this way, but does not take it for typed: it suggests nothing, and Return
            // does nothing (Chrome 150, 2026-12-26).
            return field.canSet("AXSelectedText") && Browser(check.app.bundleID)?.isChromium != true ? .insertion : .keys
        }
        // Chromium may show a value set this way without telling the page. A text area may be a rich editor, which has none.
        guard check.role == "TextField", field.canSet("AXValue"), AXTree.copy(field, "ChromeAXNodeId") == nil,
              let value = AXTree.copy(field, "AXValue") as? NSString else { return .keys }
        var caret = CFRange(location: value.length, length: 0)
        if !atEnd, let selected = AXTree.copy(field, "AXSelectedTextRange"), CFGetTypeID(selected) == AXValueGetTypeID() {
            AXValueGetValue(selected as! AXValue, .cfRange, &caret)
        }
        guard caret.location >= 0, caret.length >= 0, caret.location + caret.length <= value.length else { return .keys }
        return .value(before: value.substring(to: caret.location), after: value.substring(from: caret.location + caret.length))
    }

    private func type(_ text: String, into target: Target?, in snapshot: Snapshot, _ access: ControlAccess) async throws {
        var check: TargetCheck, isNew = false
        if let target {
            // An element gets the text after what is there, a point gets it at that point.
            let isElement = if case .element = target { true } else { false }
            (check, isNew) = try await focus(self.check(target, in: snapshot, access), atEnd: isElement)
            isNew = isNew && isElement
        } else { check = try await focused(in: snapshot, access) }
        try await write(text, into: check, isNew: isNew, access)
    }

    /// Into what has the focus, in place of whatever is selected there. `isNew` when we have just given it the focus.
    private func write(_ text: String, into field: TargetCheck, isNew: Bool, _ access: ControlAccess) async throws {
        var check = field
        var entry = Self.entry(for: check, atEnd: isNew), entered = ""
        let takesKeys = if case .keys = entry { true } else { false }
        if isNew, takesKeys, Self.textRoles.contains(check.role) { try await press(.down, .command, check: check, access) }
        // A line break in a text area is text. In a one-line field it submits, so it has to be the key.
        let keepsBreaks = !takesKeys && check.role == "TextArea"
        let fitsOneField = keepsBreaks || !text.contains { $0.isNewline || $0 == "\t" }
        // Long text goes in larger pieces, about forty, so that it takes a second or so and can still be stopped.
        // The parts of a date take one character for each key, and of a longer piece only the first: "17041991" became day 1.
        let isPart = Self.partRoles.contains(check.role)
        let units = TypingUnit.split(text, limit: isPart ? 1 : !takesKeys && fitsOneField ? max(16, text.utf16.count / 40) : 16, keepsBreaks: keepsBreaks)
        for unit in units {
            switch (unit, entry) {
            case (.text(let s), .insertion): try enter(s, as: "AXSelectedText", check)
            case (.text(let s), .value(let before, let after)):
                entered += s
                try enter(before + entered + after, as: "AXValue", check)
            case (.text(let s), .keys): try input.text(s, to: .process(check.app.processID), check: check.readyToType)
            case (.key(let key), _):
                try await press(key, [], check: check, access)
                // Return and Tab may move on to another field, where the rest belongs.
                try await Task.sleep(for: .milliseconds(40))
                check = TargetCheck.focused(in: check.app, mustBeInFront: check.mustBeInFront)
                entry = Self.entry(for: check)
                entered = ""
            }
            // What has been posted cannot be taken back, so never get far ahead of the app.
            try await Task.sleep(for: input.pace.withLock { $0 }.typing)
            // Chrome goes on to the month by itself once the day is full. Only within the same date.
            if isPart {
                try await Task.sleep(for: .milliseconds(60))
                let now = TargetCheck.focused(in: check.app, mustBeInFront: check.mustBeInFront)
                if Self.partRoles.contains(now.role), let a = now.element, let b = check.element, let c = AXTree.element(a, "AXParent"), let d = AXTree.element(b, "AXParent"), CFEqual(c, d) { check = now }
            }
        }
        if case .value(let before, let after) = entry { try await keepQuotes(before + entered + after, check) }
        if case .keys = entry { try await Task.sleep(for: Self.keysAreRead) }
    }

    /// Keys wait in the app's queue, and accessibility does not. Without a pause the next action overtakes them, moves
    /// the focus, and they land in another field. Delivery took up to 17 ms (p99).
    private static let keysAreRead = Duration.milliseconds(30)

    /// Safari's engine may still curl the quotes of the last word, some time after it was entered. Then the value
    /// is set again, which cannot enter anything twice, until it has stayed as it was meant for a while.
    private func keepQuotes(_ text: String, _ check: TargetCheck) async throws {
        guard text.contains(where: { $0 == "\"" || $0 == "'" }), let field = check.element else { return }
        func plain(_ s: String) -> String { String(s.map { "“”„".contains($0) ? "\"" : "‘’‚".contains($0) ? "'" : $0 }) }
        var calm = 0, strange = 0
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(25))
            guard let now = AXTree.copy(field, "AXValue") as? String, plain(now) == plain(text) else {
                // Gone, or changed in another way, as by a page that formats numbers: not ours to undo. But a page
                // that is busy can answer oddly once, so it has to say so a few times.
                (calm, strange) = (0, strange + 1)
                if strange == 4 { return }
                continue
            }
            strange = 0
            calm = now == text ? calm + 1 : 0
            if calm == 12 { return }
            if now != text { try enter(text, as: "AXValue", check) }
        }
        throw DriverError.partlyDone("the page keeps changing the quotes in the text")
    }

    private func enter(_ text: String, as attribute: String, _ check: TargetCheck) throws {
        guard let field = check.element else { throw DriverError.noSuchTarget }
        try check.readyToType()
        try InputPoster.refuseSecureInput()
        let error = try input.effect { AXUIElementSetAttributeValue(field, attribute as CFString, text as CFString) }
        guard error != .success else { return }
        try TargetCheck.refuse(error, check.app)
        // Typing it again could enter it twice.
        throw DriverError.partlyDone("some of the text may be missing")
    }

    /// Gives the target the keyboard focus and returns a check for whatever has it then, and whether it is new.
    /// `atEnd` leaves the caret where it is in a field that had the focus, and else puts it after the text.
    private func focus(_ check: TargetCheck, atEnd: Bool) async throws -> (TargetCheck, isNew: Bool) {
        let before = TargetCheck.focused(in: check.app, mustBeInFront: check.mustBeInFront)
        if atEnd || !check.mustBeInFront, let has = before.element, let wanted = check.element, CFEqual(has, wanted) { return (before, false) }
        /// A field inside a combo box or a web editor takes the focus for the element around it. In a window it
        /// has to be the one at that spot, not one that had the focus all along.
        func focused() -> TargetCheck? {
            let now = TargetCheck.focused(in: check.app, mustBeInFront: check.mustBeInFront)
            guard let element = now.element, let wanted = check.element, element.isInside(wanted) else { return nil }
            return CFEqual(element, wanted) || check.point.map { now.frame?.contains($0) ?? false } ?? false ? now : nil
        }
        // A web page reports the focus before it takes keys, so with full access it gets a real click.
        if let element = check.element, Self.textRoles.contains(check.role), !check.mustBeInFront || atEnd && !element.isInWebPage {
            try check.readyToPress()
            _ = try input.effect(isPreparation: true) { AXUIElementSetAttributeValue(element, "AXFocused" as CFString, true as CFBoolean) }
            if let now = try await wait(focused) {
                // The field has selected its contents. Typing adds to them; replacing is what `setValue` is for.
                if atEnd { try select(from: AXTree.copy(element, "AXNumberOfCharacters") as? Int ?? 0, length: 0, in: element) }
                return (now, true)
            }
        }
        guard check.mustBeInFront else { throw DriverError.unsupported("this element does not take text") }
        let isInPage = check.element?.isInWebPage == true
        try await input.click(at: point(check), button: .left, count: 1, flags: [], check: check.readyToClick)
        // Chrome can take longer than a quarter of a second to say so, above all in a window that has just come up.
        var now = try await wait(tries: isInPage ? 100 : 25, focused)
        if now == nil, isInPage, Self.textRoles.contains(check.role) {
            // Such a window can also swallow the first click. A second one, a second later, does nothing to a field but give it the focus.
            try await input.click(at: point(check), button: .left, count: 1, flags: [], check: check.readyToClick)
            now = try await wait(tries: 100, focused)
        }
        if let now {
            if atEnd, let element = now.element, !element.isInWebPage { try select(from: AXTree.copy(element, "AXNumberOfCharacters") as? Int ?? 0, length: 0, in: element) }
            return (now, true)
        }
        // A canvas reports no focus at all; typing there still checks the app and the window.
        guard check.element == nil else { throw DriverError.unsupported("this element does not take text") }
        return (check, true)
    }

    private func select(from start: Int, length: Int, in field: AXUIElement) throws {
        var range = CFRange(location: start, length: length)
        guard let value = AXValueCreate(.cfRange, &range) else { return }
        _ = try input.effect(isPreparation: true) { AXUIElementSetAttributeValue(field, "AXSelectedTextRange" as CFString, value) }
    }

    /// Apps answer a little late, some on the next turn of their main thread.
    private func wait<T>(_ answer: () -> T?) async throws -> T? { try await wait(tries: 25, answer) }
    private func wait<T>(tries: Int, _ answer: () -> T?) async throws -> T? {
        for _ in 0..<tries {
            if let found = answer() { return found }
            try await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }

    private static let controlRoles: Set<String> = ["Button", "Link", "MenuItem", "MenuButton", "PopUpButton", "CheckBox", "RadioButton"]
    private static let partRoles: Set<String> = ["Incrementor", "DateTimeArea", "DateField", "TimeField"]
    private static let textRoles: Set<String> = ["TextField", "TextArea", "ComboBox", "SearchField"]

    private func set(_ id: ElementID, to text: String, in snapshot: Snapshot, _ access: ControlAccess) async throws {
        let check = try await self.check(.element(id), in: snapshot, access)
        guard let element = check.element else { throw DriverError.noSuchTarget }
        if Self.textRoles.contains(check.role) {
            // Setting the value of a field without the focus changes what it shows, and its app may never hear of it.
            let field = try await focus(check, atEnd: true).0
            if case .value = Self.entry(for: field), !text.isEmpty {
                try enter(text, as: "AXValue", field)
                return try await keepQuotes(text, field)
            }
            if case .insertion = Self.entry(for: field), let field = field.element {
                try select(from: 0, length: AXTree.copy(field, "AXNumberOfCharacters") as? Int ?? 0, in: field)
            } else { try await selectAll(in: field, access) }
            guard !text.isEmpty else { return try await press(.delete, [], check: field, access) }
            // Not by way of `type`, which gives the focus once more: inside a combo box that put the caret at the end again, and
            // the new text came after the old instead of in its place.
            return try await write(text, into: field, isNew: false, access)
        }
        if check.role == "PopUpButton" { return element.isInWebPage && access == .full ? try await chooseInPage(text, from: check, in: snapshot) : try await choose(text, from: check) }
        let value: CFTypeRef = if AXTree.copy(element, "AXValue") is NSNumber, let n = Double(text) { n as CFNumber } else { text as CFString }
        try check.readyToPress()
        let error = try input.effect { AXUIElementSetAttributeValue(element, "AXValue" as CFString, value) }
        // Browsers say yes to a new value for a slider and leave it where it was. Its two steps they do take.
        if check.role == "Slider", error != .cannotComplete, let wanted = Double(text) { return try await slide(element, to: wanted, check) }
        guard error != .success, error != .cannotComplete else { return }
        try TargetCheck.refuse(error, check.app)
        throw DriverError.unsupported("this field cannot be set directly")
    }

    /// One step after the other, as with the arrow keys, until it is there or as near as its steps allow.
    private func slide(_ slider: AXUIElement, to wanted: Double, _ check: TargetCheck) async throws {
        func now() -> Double? { (AXTree.copy(slider, "AXValue") as? NSNumber)?.doubleValue }
        guard var at = now() else { throw DriverError.unsupported("this slider does not say where it stands") }
        for _ in 0..<200 where at != wanted {
            let step = at < wanted ? "AXIncrement" : "AXDecrement"
            try check.readyToPress()
            guard try input.effect({ AXUIElementPerformAction(slider, step as CFString) }) == .success else { break }
            // Chrome tells the new value more than half a second later.
            var next = at
            for _ in 0..<100 where next == at { try await Task.sleep(for: .milliseconds(20)); next = now() ?? at }
            guard next != at else { break }
            // Its steps are too large to meet it. Nearest is best.
            let isPast = (at < wanted) != (next < wanted) && next != wanted
            if isPast, abs(next - wanted) >= abs(at - wanted) { _ = try input.effect { AXUIElementPerformAction(slider, (step == "AXIncrement" ? "AXDecrement" : "AXIncrement") as CFString) }; return }
            at = next
            if isPast { return }
        }
        guard at == wanted else { throw DriverError.partlyDone("the slider stands at \(at.formatted(.number.grouping(.never))) and goes no further; drag it or use the arrow keys") }
    }

    /// The same for a page. Chrome says only late, and not always, that its list belongs to the button, and what lies at a place it answers
    /// from memory. So this looks at the screen again, as the model would between two steps, and presses what is new there.
    private func chooseInPage(_ name: String, from check: TargetCheck, in snapshot: Snapshot) async throws {
        guard let button = check.element else { throw DriverError.noSuchTarget }
        guard AXTree.copy(button, "AXValue") as? String != name else { return }
        let old = Set(snapshot.elements.filter { $0.role == "MenuItem" }.map { "\($0.label) \($0.frame.map { "\($0)" } ?? "")" })
        guard try press(check, .left) else { throw DriverError.unsupported("this pop-up does not open; click it") }
        var entries: [UIElement] = []
        for _ in 0..<6 where !entries.contains(where: { !$0.label.isEmpty }) {
            // Pressed as soon as it can be read, the list closes and nothing has been chosen.
            try await Task.sleep(for: .milliseconds(300))
            entries = try await perception.observe(.elements).elements.filter { $0.role == "MenuItem" && !old.contains("\($0.label) \($0.frame.map { "\($0)" } ?? "")") }
        }
        guard !entries.isEmpty else { throw DriverError.partlyDone("the pop-up was pressed, but its list cannot be read; look at the screen and choose there") }
        let hits = entries.filter { $0.label == name }
        guard hits.count == 1, hits[0].isEnabled else {
            try await press(.escape, [], check: TargetCheck(app: check.app, mustBeInFront: true), .full)
            throw DriverError.unsupported("nothing was chosen: the pop-up has no single entry with that exact name, but these: \(entries.map(\.label).filter { !$0.isEmpty }.prefix(30).joined(separator: ", "))")
        }
        let entry = try await perception.handle(hits[0].id).ref
        try check.inFront()
        try check.unchanged()
        try TargetCheck.refuse(input.effect { AXUIElementPerformAction(entry, "AXPress" as CFString) }, check.app)
    }

    /// Opens a pop-up and presses the entry with exactly this name, as a person would. Anything else closes it again.
    private func choose(_ name: String, from check: TargetCheck) async throws {
        guard let button = check.element else { throw DriverError.noSuchTarget }
        guard AXTree.copy(button, "AXValue") as? String != name else { return }
        func isMenu(_ e: AXUIElement) -> Bool { AXTree.copy(e, "AXRole") as? String == "AXMenu" }
        /// In AppKit the menu hangs below the button. Web pages show one that belongs to nothing, but it opens over the button.
        func entries() -> [AXUIElement]? {
            var menu = (AXTree.copy(button, "AXChildren") as? [AXUIElement])?.first(where: isMenu)
            if menu == nil, let p = check.point, let hit = AXTree.live(at: p), hit.processID == check.app.processID { menu = hit.handle.ref.ancestors.first(where: isMenu) }
            let all = menu.flatMap { AXTree.copy($0, "AXChildren") as? [AXUIElement] } ?? []
            return all.isEmpty ? nil : all
        }
        guard try press(check, .left) else { throw DriverError.unsupported("this pop-up does not open; click it") }
        guard let menu = try await wait(entries) else { throw DriverError.partlyDone("the pop-up was pressed, but its list cannot be read; look at the screen and choose there") }
        let names = menu.map { AXTree.copy($0, "AXTitle") as? String ?? "" }, hits = names.indices.filter { names[$0] == name }
        guard hits.count == 1, AXTree.copy(menu[hits[0]], "AXEnabled") as? Bool != false else {
            _ = try input.effect(isPreparation: true) { menu.first.flatMap { AXTree.element($0, "AXParent") }.map { AXUIElementPerformAction($0, "AXCancel" as CFString) } }
            let known = names.filter { !$0.isEmpty }.prefix(30).joined(separator: ", ")
            throw DriverError.unsupported("nothing was chosen: the pop-up has no single entry with that exact name, but these: \(known)")
        }
        // The list is open and read, and the button must still be what it was.
        try check.unchanged()
        try TargetCheck.refuse(input.effect { AXUIElementPerformAction(menu[hits[0]], "AXPress" as CFString) }, check.app)
    }

    /// ⌘A goes from the app to its page and back before it selects anything, and a key sent meanwhile overtakes
    /// it. So wait until the selection is there: Delete would take one character instead of all.
    private func selectAll(in check: TargetCheck, _ access: ControlAccess) async throws {
        func selected() -> Int? {
            guard let field = check.element, let range = AXTree.copy(field, "AXSelectedTextRange"), CFGetTypeID(range) == AXValueGetTypeID() else { return nil }
            var found = CFRange(location: 0, length: 0)
            AXValueGetValue(range as! AXValue, .cfRange, &found)
            return found.length
        }
        let old = check.element.flatMap { AXTree.copy($0, "AXValue") as? NSString }
        try await press(.character("a"), .command, check: check, access)
        guard let old, old.length > 0, selected() != nil else { return try await Task.sleep(for: .milliseconds(100)) }
        // A rich editor counts differently from its own value, so there any selection has to do.
        let isPlain = check.role == "TextField"
        guard try await wait({ (selected() ?? 0) >= (isPlain ? old.length : 1) ? true : nil }) != nil || !isPlain else {
            throw DriverError.partlyDone("the old text could not be selected, so nothing was replaced")
        }
    }

    // MARK: Scrolling without the mouse

    /// Whole pages, because accessibility does not say how long the content is.
    private func scrollPages(_ check: TargetCheck, dx: Double, dy: Double) throws {
        guard let area = check.element?.ancestors.first(where: { AXTree.copy($0, "AXRole") as? String == "AXScrollArea" }), let size = AXTree.live(area)?.frame?.size else {
            throw DriverError.unsupported("there is nothing to scroll there")
        }
        for (name, distance, page) in [("AXVerticalScrollBar", dy, size.height), ("AXHorizontalScrollBar", dx, size.width)] where distance != 0 {
            let wanted = distance > 0 ? "AXIncrementPage" : "AXDecrementPage"
            guard let bar = AXTree.element(area, name), let button = (AXTree.copy(bar, "AXChildren") as? [AXUIElement])?.first(where: { AXTree.copy($0, "AXSubrole") as? String == wanted }) else {
                throw DriverError.unsupported("this cannot be scrolled without access to all apps")
            }
            for _ in 0..<max(1, Int((abs(distance) / page).rounded())) {
                try check.unchanged()
                try TargetCheck.refuse(input.effect { AXUIElementPerformAction(button, "AXPress" as CFString) }, check.app)
            }
        }
    }
}

extension CGMouseButton {
    init(_ b: MouseButton) { self = switch b { case .left: .left; case .right: .right; case .middle: .center } }
}
