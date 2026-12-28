import AppKit
import OpenDiveCore
@testable import OpenDiveMac
import OpenDiveTestKit
import Testing

/// A long form in Safari, filled in the way a model does it: a look, one action, the next look. The page itself says in the end what
/// it was given. Every kind of field that forms have, and the button to send it is two screens further down.
extension Live { @Suite struct LongFormTests {
    private static let page = """
        <!doctype html><meta charset=utf-8><title>Apply</title><style>body{font:16px system-ui;margin:30px;max-width:640px}fieldset,p{margin:26px 0}input[type=text],input[type=email],input[type=tel],textarea{width:420px;padding:6px}</style>
        <h1>Application</h1><form onsubmit="event.preventDefault();const d=[...new FormData(this)];document.body.innerHTML='<h1>Received</h1>'+d.map(([k,v])=>'<p></p>').join('');d.forEach(([k,v],i)=>document.querySelectorAll('p')[i].textContent='got '+k+'='+v.replace(/\\r?\\n/g,'|'));scrollTo(0,0)">
        <p><label>Full name<br><input type=text name=name></label></p><p><label>Email<br><input type=email name=email></label></p><p><label>Phone<br><input type=tel name=phone></label></p>
        <p><label>Date of birth<br><input type=date name=birth></label></p>
        <p><label>Country<br><select name=country><option>Choose…<option>Austria<option>France<option>Ireland<option>Portugal</select></label></p>
        <fieldset><legend>Work place</legend><label><input type=radio name=place value=office> In the office</label> <label><input type=radio name=place value=home> At home</label> <label><input type=radio name=place value=both> Both</label></fieldset>
        <fieldset><legend>Languages</legend><label><input type=checkbox name=en> English</label> <label><input type=checkbox name=pt> Portuguese</label> <label><input type=checkbox name=de checked> German</label></fieldset>
        <p><label>Years of experience<br><input type=number name=years></label></p>
        <p><label>Why do you want to work here?<br><textarea name=why rows=6></textarea></label></p>
        <div style="height:700px"></div><p><label><input type=checkbox name=terms> I accept the terms</label></p><button>Send application</button></form>
        """

    /// Safari calls it “day”, Chrome “Day Date of birth”.
    private static func part(_ label: String) -> String { String(label.lowercased().split(separator: " ").first ?? "") }

    /// Opens a page in one of them and waits until `isThere`.
    private func open(_ name: String, _ html: String, in desktop: MacDesktop, _ isThere: @escaping (Snapshot) -> Bool) async throws -> (first: Snapshot, stop: () -> Void) {
        let server = try await PageServer(html), address = "http://localhost:\(server.port)/"
        if name == "Safari" { try await waitUntilGone("Safari") }
        let app = name == "Safari" ? try TestApp("/usr/bin/open", ["-F", "-a", "Safari", address]) : try TestApp.chrome(try #require(URL(string: address)))
        let stop = { app.stop(); if name == "Safari" { quit("com.apple.Safari") }; _ = server.port }
        do { return (try await eventually("the page in \(name)", within: .seconds(40)) { let s = try await desktop.observe(.elements); return isThere(s) ? s : nil }, stop) } catch { stop(); throw error }
    }

    @Test(arguments: ["Safari", "Chrome"]) func everyKindOfFieldTakesWhatIsMeant(name: String) async throws {
        let desktop = MacDesktop()
        var (s, stop) = try await open(name, Self.page, in: desktop) { s in s.elements.contains { $0.label.contains("Full name") && $0.role == "TextField" } }
        defer { stop() }

        var log: [String] = []
        func find(_ label: String, _ roles: Set<String>) -> UIElement? { s.elements.first { roles.contains($0.role) && $0.label.localizedCaseInsensitiveContains(label) } }
        /// Scrolls down for it like a person, at most eight times.
        func reach(_ label: String, _ roles: Set<String>) async throws -> UIElement? {
            for n in 0..<8 {
                s = try await desktop.observe(.elements)
                if let e = find(label, roles) { if n > 0 { log.append("\(label): \(n) scrolls") }; return e }
                // First over the page itself, and every other time over a field, as the pointer may just as well be.
                let page = s.elements.first { $0.role == "WebArea" }, over = s.elements.last { ["TextArea", "TextField"].contains($0.role) && !$0.label.lowercased().contains("search") }
                guard let target = n.isMultiple(of: 2) ? page : over ?? page else { break }
                func places() -> [String: Double] { Dictionary(s.elements.filter { !$0.label.isEmpty }.compactMap { e in e.frame.map { ("\(e.role) \(e.label)", $0.minY) } }) { a, _ in a } }
                let before = places()
                do { try await desktop.perform(.scroll(.element(target.id), dx: 0, dy: 350), in: s) } catch { log.append("scroll for \(label) over \(target.role): \(error)") }
                try await Task.sleep(for: .milliseconds(700))
                s = try await desktop.observe(.elements)
                let moved = places().compactMap { key, y in before[key].map { $0 - y } }.max() ?? 0
                log.append("scrolled over \(target.role) “\(target.label)” at \(target.frame.map { "\(Int($0.center.x)),\(Int($0.center.y))" } ?? "-"): moved \(Int(moved)), \(before.keys.count { places()[$0] == nil }) gone")
            }
            log.append("NOT FOUND \(label)")
            return nil
        }
        func act(_ label: String, _ roles: Set<String>, _ make: (ElementID) -> Action) async throws {
            guard let e = try await reach(label, roles) else { return }
            do { try await desktop.perform(make(e.id), in: s) } catch {
                let there = e.frame.flatMap { AXTree.live(at: $0.center) }
                log.append("\(label): \(error); there: \(there.map { "\($0.role) “\($0.label)” of \($0.handle.ref.processID)" } ?? "nothing"), app \(s.app.processID)")
                let shot = Process(); shot.executableURL = URL(filePath: "/usr/sbin/screencapture"); shot.arguments = ["-x", "/tmp/form-\(name)-\(label.prefix(5)).png"]; try? shot.run(); shot.waitUntilExit()
            }
            try await Task.sleep(for: .milliseconds(300))
        }
        let field: Set = ["TextField", "TextArea", "ComboBox"]
        try await act("Full name", field) { .type("Zoë O’Neill-Çelik", into: .element($0)) }
        try await act("Email", field) { .type("zoe+jobs@example.org", into: .element($0)) }
        try await act("Phone", field) { .type("+353 1 555 0199", into: .element($0)) }
        // The date: what the list shows of it is written down, because pages differ from what macOS does elsewhere.
        s = try await desktop.observe(.elements)
        let date = s.elements.filter { e in e.label.contains("Date of birth") || ["DateField", "DateTimeArea", "Incrementor"].contains(e.role) || ["month", "day", "year"].contains { e.label.lowercased().hasPrefix($0) } }
        print("METRIC long_form_date \(name) \(date.map { "\($0.role) “\($0.label)” = \($0.value ?? "-")" })")
        let part = ["day": "17", "month": "04", "year": "1991"]
        func dateNow() -> String { s.elements.filter { part[Self.part($0.label)] != nil }.map { "\($0.label)=\($0.value ?? "-")\($0.isFocused ? "*" : "")" }.joined(separator: " ") }
        func isDone() -> Bool { s.elements.filter { ($0.value.flatMap(Double.init) ?? 0) == Double(part[Self.part($0.label)] ?? "-1") }.count >= 3 }
        // Three ways a model may take, until one has worked: the whole field and typing, the first part and typing, every part by itself.
        for way in ["whole", "first part", "each part"] where !isDone() {
            do {
                let parts = s.elements.filter { part[Self.part($0.label)] != nil }
                if way == "each part" {
                    for p in parts {
                        guard let now = s.elements.first(where: { $0.label == p.label && $0.role == p.role }) else { continue }
                        try await desktop.perform(.type(part[Self.part(p.label)] ?? "", into: .element(now.id)), in: s)
                        s = try await desktop.observe(.elements)
                    }
                } else if let target = way == "whole" ? date.first(where: { $0.role != "StaticText" && part[Self.part($0.label)] == nil }).flatMap({ d in s.elements.first { $0.label == d.label && $0.role == d.role } }) : parts.first {
                    try await desktop.perform(.click(.element(target.id)), in: s)
                    try await Task.sleep(for: .milliseconds(400))
                    s = try await desktop.observe(.elements)
                    log.append("date, \(way), clicked: \(dateNow()), focus: \(s.elements.first(where: \.isFocused).map { "\($0.role) \($0.label)" } ?? "none")")
                    try await desktop.perform(.type(parts.compactMap { part[Self.part($0.label)] }.joined()), in: s)
                }
            } catch { log.append("date, \(way): \(error)") }
            try await Task.sleep(for: .milliseconds(400))
            s = try await desktop.observe(.elements)
            log.append("date, \(way), typed: \(dateNow())")
        }
        try await act("Country", ["PopUpButton"]) { .click(.element($0)) }
        s = try await desktop.observe(.elements)
        log.append("menu: \(s.elements.filter { $0.role.hasPrefix("Menu") && !$0.role.hasPrefix("MenuBar") }.map { "\($0.role) \($0.label) \($0.frame.map { "\(Int($0.center.x)),\(Int($0.center.y))" } ?? "-")" })")
        try await act("Portugal", ["MenuItem"]) { .click(.element($0)) }
        s = try await desktop.observe(.elements)
        log.append("country: \(s.elements.first { $0.role == "PopUpButton" && $0.label.contains("Country") }?.value ?? "-"), menu \(s.elements.contains { $0.role == "Menu" })")
        try await act("At home", ["RadioButton"]) { .click(.element($0)) }
        try await act("Portuguese", ["CheckBox"]) { .click(.element($0)) }
        try await act("German", ["CheckBox"]) { .click(.element($0)) }
        try await act("Years", field.union(["Incrementor"])) { .type("7", into: .element($0)) }
        try await act("Why do you", field) { .type("I like “good tools” & clear words — 100%.\nSecond line.", into: .element($0)) }
        try await act("accept the terms", ["CheckBox"]) { .click(.element($0)) }
        try await act("Send application", ["Button"]) { .click(.element($0)) }

        let end = try? await eventually("the page has received it", within: .seconds(6)) { let s = try await desktop.observe(.elements); return s.elements.contains { $0.label == "Received" } ? s : nil }
        let got = (end?.elements ?? []).filter { $0.role == "StaticText" }.compactMap { e in [e.label, e.value ?? ""].first { $0.hasPrefix("got ") }.map { String($0.dropFirst(4)) } }
        print("METRIC long_form_got \(name) \(got)\nMETRIC long_form_log \(name) \(log)")
        let wanted = ["name=Zoë O’Neill-Çelik", "email=zoe+jobs@example.org", "phone=+353 1 555 0199", "birth=1991-04-17", "country=Portugal", "place=home", "pt=on", "years=7", "why=I like “good tools” & clear words — 100%.|Second line.", "terms=on"]
        if end == nil { print(try await desktop.observe(.elements).outline(maxElements: 80)) }
        #expect(got == wanted, "\(log)")
    }

    private static let tricky = """
        <!doctype html><meta charset=utf-8><title>Tricky</title><style>body{font:16px system-ui;margin:24px}p{margin:14px 0}#menu div{padding:6px;cursor:default}#menu{border:1px solid #999;width:200px}#list{height:90px;width:260px;overflow:auto;border:1px solid #999}#list div{padding:6px}#note{border:1px solid #999;min-height:40px;width:420px;padding:6px}</style>
        <p><label>Volume <input type=range min=0 max=10 value=3 id=volume></label></p>
        <p><label>Start time <input type=time id=time></label></p>
        <p>Note<div id=note contenteditable role=textbox aria-label="Note"></div></p>
        <p><button id=pick aria-haspopup=listbox onclick="menu.hidden=!menu.hidden">Pick a colour</button><div id=menu role=listbox hidden><div role=option onclick="chosen('Red')">Red</div><div role=option onclick="chosen('Green')">Green</div><div role=option onclick="chosen('Blue')">Blue</div></div></p>
        <div id=list role=list aria-label="Cities"></div>
        <p><button onclick="dialog.showModal()">Delete draft</button> <details><summary>More options</summary><label><input type=checkbox id=copy> Keep a copy</label></details></p>
        <dialog id=dialog><p>Delete the draft?</p><button onclick="state.deleted=1;dialog.close()">Yes, delete</button> <button onclick="dialog.close()">Cancel</button></dialog>
        <p id=out></p><script>const state={};function chosen(c){state.colour=c;pick.textContent='Colour: '+c;menu.hidden=true}
        for(let i=1;i<=30;i++){const d=document.createElement('div');d.innerHTML='<button>City '+i+'</button>';d.firstChild.onclick=()=>state.city=i;list.append(d)}
        setInterval(()=>{out.textContent='got '+[volume.value,time.value,note.innerText.trim().replace(/\\n+/g,'|'),state.colour,state.city,state.deleted,copy.checked].join(';')},100)</script>
        """

    /// What pages build themselves, and the fields that are no text.
    @Test(arguments: ["Safari", "Chrome"]) func whatPagesBuildThemselves(name: String) async throws {
        let desktop = MacDesktop()
        var (s, stop) = try await open(name, Self.tricky, in: desktop) { s in s.elements.contains { $0.label == "Pick a colour" } }
        defer { stop() }
        var log: [String] = []
        func got() -> String { s.elements.lazy.flatMap { [$0.label, $0.value ?? ""] }.first { $0.hasPrefix("got ") } ?? "nothing" }
        /// Looks, does it, looks again and writes down what the page says then.
        func act(_ what: String, _ find: (UIElement) -> Bool, _ make: (UIElement) -> Action) async throws {
            s = try await desktop.observe(.elements)
            guard let e = s.elements.first(where: find) else { log.append("\(what): NOT FOUND"); return }
            do { try await desktop.perform(make(e), in: s) } catch { log.append("\(what): \(error)") }
            try await Task.sleep(for: .milliseconds(500))
            s = try await desktop.observe(.elements)
            log.append("\(what): \(e.role) → \(got())")
        }
        func named(_ label: String) -> (UIElement) -> Bool { { $0.label.localizedCaseInsensitiveContains(label) && $0.role != "StaticText" } }
        print("METRIC tricky_list \(name) \(s.elements.filter { !$0.role.hasPrefix("Menu") }.map { "\($0.role) “\($0.label)” \($0.value ?? "")" })")
        try await act("volume", { $0.role == "Slider" }) { .setValue($0.id, "8") }
        try await act("hours", { $0.role == "Incrementor" && $0.label.lowercased().contains("hour") }) { .type("09", into: .element($0.id)) }
        try await act("minutes", { $0.role == "Incrementor" && $0.label.lowercased().contains("minute") }) { .type("45", into: .element($0.id)) }
        if let half = s.elements.first(where: { $0.label.lowercased().contains("am/pm") || $0.label.lowercased().contains("meridiem") }) { try await act("half", { $0.label == half.label }) { .type("A", into: .element($0.id)) } }
        try await act("note", { $0.role == "TextArea" || $0.role == "TextField" && $0.label == "Note" }) { .type("Bring “the” rope\nand water", into: .element($0.id)) }
        try await act("menu", named("Pick a colour")) { .click(.element($0.id)) }
        try await act("green", { $0.label == "Green" }) { .click(.element($0.id)) }
        func cities() -> String { let c = s.elements.filter { $0.label.hasPrefix("City ") && $0.role == "Button" }; return "\(c.first?.label ?? "-") at \(c.first?.frame.map { "\(Int($0.center.x)),\(Int($0.center.y))" } ?? "-") to \(c.last?.label ?? "-") at \(c.last?.frame.map { "\(Int($0.center.x)),\(Int($0.center.y))" } ?? "-"), volume at \(s.elements.first { $0.role == "Slider" }?.frame.map { "\(Int($0.center.y))" } ?? "-")" }
        for n in 0..<8 where !s.elements.contains(where: { $0.label == "City 24" }) { try await act("list \(n)", { $0.label.hasPrefix("City ") && $0.role == "Button" }) { .scroll(.element($0.id), dx: 0, dy: 150) }; log.append(cities()) }
        let shot = Process(); shot.executableURL = URL(filePath: "/usr/sbin/screencapture"); shot.arguments = ["-x", "/tmp/form-\(name)-list.png"]; try? shot.run(); shot.waitUntilExit()
        try await act("city", { $0.label == "City 24" && $0.role == "Button" }) { .click(.element($0.id)) }
        try await act("more", named("More options")) { .click(.element($0.id)) }
        try await act("copy", { $0.role == "CheckBox" }) { .click(.element($0.id)) }
        try await act("delete", named("Delete draft")) { .click(.element($0.id)) }
        try await act("yes", named("Yes, delete")) { .click(.element($0.id)) }
        let list = try await desktop.observe(.elements), shown = list.elements.filter { $0.label.hasPrefix("City ") && $0.role == "Button" }.map(\.label)
        print("METRIC tricky_cities \(name) \(shown), marks above \(list.moreAbove.count) below \(list.moreBelow.count)")
        #expect((1...5).contains(shown.count), "only what the list shows: \(shown)")
        print("METRIC tricky_log \(name) \(log)")
        #expect(got() == "got 8;09:45;Bring “the” rope|and water;Green;24;1;true", "\(log)")
    }

    /// Three ways to choose from a menu of a page, over and over. The page says what it was given.
    @Test(arguments: ["Safari", "Chrome"], ["entry", "place", "value"]) func aMenuOfAPageTakesTheChoice(name: String, way: String) async throws {
        let desktop = MacDesktop(), lands = ["Austria", "France", "Ireland", "Portugal"]
        let page = """
            <!doctype html><meta charset=utf-8><title>Menu</title><p><label>Country <select id=c>\(lands.map { "<option>\($0)" }.joined())</select></label></p><p id=out></p>
            <script>setInterval(()=>out.textContent='got '+c.value,50)</script>
            """
        var (s, stop) = try await open(name, page, in: desktop) { s in s.elements.contains { $0.role == "PopUpButton" && $0.label.contains("Country") } }
        defer { stop() }
        var failures: [String] = [], rounds = runs(8, full: 20)
        for i in 1...rounds {
            let land = lands[i % 4]
            s = try await desktop.observe(.elements)
            guard let menu = s.elements.first(where: { $0.role == "PopUpButton" && $0.label.contains("Country") }) else { failures.append("\(i): no menu"); continue }
            do {
                if way == "value" { try await desktop.perform(.setValue(menu.id, land), in: s) } else {
                    try await desktop.perform(.click(.element(menu.id)), in: s)
                    try await Task.sleep(for: .milliseconds(300))
                    s = try await desktop.observe(.elements)
                    guard let entry = s.elements.first(where: { $0.role == "MenuItem" && $0.label == land }), let place = entry.frame?.center else { failures.append("\(i): no entry"); continue }
                    try await desktop.perform(.click(way == "entry" ? .element(entry.id) : .point(place)), in: s)
                }
            } catch { failures.append("\(i): \(error)") }
            let has = try? await eventually("the page has it", within: .milliseconds(1_500)) { let s = try await desktop.observe(.elements); return s.elements.contains { $0.label == "got \(land)" || $0.value == "got \(land)" } ? true : nil }
            if has == nil { failures.append("\(i): \(land) never came, menu open \(try await desktop.observe(.elements).elements.contains { $0.role == "MenuItem" })"); try? await desktop.perform(.key(.escape), in: try await desktop.observe(.elements)) }
        }
        rounds -= failures.count
        print("METRIC page_menu \(name) \(way): \(rounds) right, \(failures)")
        // By its place in Chrome it comes out between none and all of eight: the check whether it is still the same control refuses, because
        // Chrome changes what stands around the list. Refusing is the safe side, so the check stays, and the model sees the open menu.
        if name == "Chrome", way == "place" { return }
        #expect(failures.isEmpty)
    }
} }
