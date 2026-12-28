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

    @Test func everyKindOfFieldTakesWhatIsMeant() async throws {
        let server = try await PageServer(Self.page), desktop = MacDesktop()
        try await waitUntilGone("Safari")
        let open = try TestApp("/usr/bin/open", ["-F", "-a", "Safari", "http://localhost:\(server.port)/"])
        defer { open.stop(); quit("com.apple.Safari") }
        var s = try await eventually("the form", within: .seconds(25)) { let s = try await desktop.observe(.elements); return s.elements.contains { $0.label.contains("Full name") && $0.role == "TextField" } ? s : nil }

        var log: [String] = []
        func find(_ label: String, _ roles: Set<String>) -> UIElement? { s.elements.first { roles.contains($0.role) && $0.label.localizedCaseInsensitiveContains(label) } }
        /// Scrolls down for it like a person, at most eight times.
        func reach(_ label: String, _ roles: Set<String>) async throws -> UIElement? {
            for n in 0..<8 {
                s = try await desktop.observe(.elements)
                if let e = find(label, roles) { if n > 0 { log.append("\(label): \(n) scrolls") }; return e }
                // First over the page itself, and every other time over a field, as the pointer may just as well be.
                let page = s.elements.first { $0.role == "WebArea" }, over = s.elements.last { ["TextArea", "TextField"].contains($0.role) && $0.label != "smart search field" }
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
            do { try await desktop.perform(make(e.id), in: s) } catch { log.append("\(label): \(error)") }
            try await Task.sleep(for: .milliseconds(300))
        }
        let field: Set = ["TextField", "TextArea", "ComboBox"]
        try await act("Full name", field) { .type("Zoë O’Neill-Çelik", into: .element($0)) }
        try await act("Email", field) { .type("zoe+jobs@example.org", into: .element($0)) }
        try await act("Phone", field) { .type("+353 1 555 0199", into: .element($0)) }
        // The date: what the list shows of it is written down, because pages differ from what macOS does elsewhere.
        s = try await desktop.observe(.elements)
        let date = s.elements.filter { e in e.label.contains("Date of birth") || ["DateField", "DateTimeArea", "Incrementor"].contains(e.role) || ["month", "day", "year"].contains { e.label.lowercased().hasPrefix($0) } }
        print("METRIC long_form_date \(date.map { "\($0.role) “\($0.label)” = \($0.value ?? "-")" })")
        let part = ["day": "17", "month": "04", "year": "1991"]
        func dateNow() -> String { s.elements.filter { part[$0.label.lowercased()] != nil }.map { "\($0.label)=\($0.value ?? "-")\($0.isFocused ? "*" : "")" }.joined(separator: " ") }
        func isDone() -> Bool { s.elements.filter { ($0.value.flatMap(Double.init) ?? 0) == Double(part[$0.label.lowercased()] ?? "-1") }.count >= 3 }
        // Three ways a model may take, until one has worked: the whole field and typing, the first part and typing, every part by itself.
        for way in ["whole", "first part", "each part"] where !isDone() {
            do {
                let parts = s.elements.filter { part[$0.label.lowercased()] != nil }
                if way == "each part" {
                    for p in parts {
                        guard let now = s.elements.first(where: { $0.label == p.label && $0.role == p.role }) else { continue }
                        try await desktop.perform(.type(part[p.label.lowercased()] ?? "", into: .element(now.id)), in: s)
                        s = try await desktop.observe(.elements)
                    }
                } else if let target = way == "whole" ? date.first(where: { $0.role != "StaticText" && part[$0.label.lowercased()] == nil }).flatMap({ d in s.elements.first { $0.label == d.label && $0.role == d.role } }) : parts.first {
                    try await desktop.perform(.click(.element(target.id)), in: s)
                    try await Task.sleep(for: .milliseconds(400))
                    s = try await desktop.observe(.elements)
                    log.append("date, \(way), clicked: \(dateNow()), focus: \(s.elements.first(where: \.isFocused).map { "\($0.role) \($0.label)" } ?? "none")")
                    try await desktop.perform(.type(parts.compactMap { part[$0.label.lowercased()] }.joined()), in: s)
                }
            } catch { log.append("date, \(way): \(error)") }
            try await Task.sleep(for: .milliseconds(400))
            s = try await desktop.observe(.elements)
            log.append("date, \(way), typed: \(dateNow())")
        }
        try await act("Country", ["PopUpButton"]) { .click(.element($0)) }
        try await act("Portugal", ["MenuItem"]) { .click(.element($0)) }
        try await act("At home", ["RadioButton"]) { .click(.element($0)) }
        try await act("Portuguese", ["CheckBox"]) { .click(.element($0)) }
        try await act("German", ["CheckBox"]) { .click(.element($0)) }
        try await act("Years", field.union(["Incrementor"])) { .type("7", into: .element($0)) }
        try await act("Why do you", field) { .type("I like “good tools” & clear words — 100%.\nSecond line.", into: .element($0)) }
        try await act("accept the terms", ["CheckBox"]) { .click(.element($0)) }
        try await act("Send application", ["Button"]) { .click(.element($0)) }

        let end = try? await eventually("the page has received it", within: .seconds(6)) { let s = try await desktop.observe(.elements); return s.elements.contains { $0.label == "Received" } ? s : nil }
        let got = (end?.elements ?? []).filter { $0.role == "StaticText" }.compactMap { e in [e.label, e.value ?? ""].first { $0.hasPrefix("got ") }.map { String($0.dropFirst(4)) } }
        print("METRIC long_form_got \(got)\nMETRIC long_form_log \(log)")
        let wanted = ["name=Zoë O’Neill-Çelik", "email=zoe+jobs@example.org", "phone=+353 1 555 0199", "birth=1991-04-17", "country=Portugal", "place=home", "pt=on", "years=7", "why=I like “good tools” & clear words — 100%.|Second line.", "terms=on"]
        if end == nil { print(try await desktop.observe(.elements).outline(maxElements: 80)) }
        #expect(got == wanted, "\(log)")
    }
} }
