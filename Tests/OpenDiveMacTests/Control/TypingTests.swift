import AppKit
import OpenDiveCore
import OpenDiveMac
import Testing

extension Live { @Suite struct TypingTests {
    /// Text of a kind the field takes, and what the field should hold afterwards.
    static func sample(for field: String) -> (typed: String, expected: String) {
        let pieces = ["teh", "\"quoted\"", "dont", "Héllo", "你好", "✈️", "👩‍👩‍👧‍👦", "a -- b", "recieve", "x=1;", "naïve", "(c)", "...", "1/2", "omw"]
        let digits = String((0..<12).map { _ in "0123456789".randomElement()! })
        func words(_ list: [String], _ count: Int) -> String { (0..<count).map { _ in list.randomElement()! }.joined(separator: " ") }
        switch field {
        case "Masked": return (digits, digits)
        case "Formatting": return (digits, stride(from: 0, to: 12, by: 3).map { String(digits.dropFirst($0).prefix(3)) }.joined(separator: "-"))
        case "Completing":
            let text = words(["umbrella", "raincoat", "sunflower", "um", "rainy"], 4) + " end"
            return (text, text)
        case "Correcting":
            let text = (0..<Int.random(in: 1...3)).map { _ in words(pieces, 4) }.joined(separator: "\n")
            return (text, text)
        default:
            let text = words(pieces, .random(in: 1...8))
            return (text, text)
        }
    }

    @Test func everyCharacterArrivesExactlyOnce() async throws {
        let desktop = MacDesktop(), count = runs(35, full: 500)
        let native = ["Plain", "Slow", "Masked", "Formatting", "Completing", "Correcting"]
        var wrong: [String] = [], reported = 0
        do {
            let stage = try await Stage("fields", in: desktop)
            for i in 0..<count where i % 7 != 6 {
                let field = native[i % 7], (typed, expected) = Self.sample(for: field)
                // Every other time the driver has to give the field the focus itself.
                try await stage.run(i % 2 == 0 ? "clear \(field)" : "clear Plain")
                let error = try await desktop.attempt { .type(typed, into: .element(try $0.id(field))) }
                let value = try await stage.value(field)
                if error != nil || value.shown != expected || value.seen != expected { wrong.append("\(field): \(error?.description ?? "") \(typed) -> \(value)") }
            }
        }
        do { // A web page, which gets keys.
            let stage = try await Stage("web", in: desktop)
            try await stage.wait(for: "ready") { $0.kind == "web" }
            for _ in 0..<(count / 7) {
                let (typed, expected) = Self.sample(for: "Web")
                try await stage.run("reset")
                let error = try await desktop.attempt { .type(typed, into: .element(try $0.id("Web field"))) }
                let value = try await stage.webValue(expecting: expected)
                // A page may insist on its own quotes. That has to be said, and nothing may be missing or doubled.
                if case .partlyDone? = error, value.map({ "“”".contains($0) ? "\"" : $0 }) == Array(expected) { reported += 1; continue }
                if error != nil || value != expected { wrong.append("Web: \(error?.description ?? "") \(typed) -> \(value)") }
            }
        }
        print("METRIC typing_wrong=\(wrong.count) reported=\(reported) of \(count)")
        #expect(wrong == [])
    }

    @Test func speed() async throws {
        let desktop = MacDesktop(), text = String(repeating: "The quick brown fox jumps over it. ", count: 60)
        let fields = try await Stage("fields", in: desktop)
        for field in ["Plain", "Correcting", "Slow"] {
            try await fields.run("clear \(field)")
            let start = uptime()
            #expect(try await desktop.attempt { .type(text, into: .element(try $0.id(field))) } == nil)
            print("METRIC typing_\(field) chars_per_second=\(Int(Double(text.count) / milliseconds(since: start) * 1000))")
            #expect(try await fields.value(field).seen == text)
        }
        let web = try await Stage("web", in: desktop)
        try await web.wait(for: "ready") { $0.kind == "web" }
        try await web.run("reset")
        let start = uptime(), short = String(text.prefix(420))
        #expect(try await desktop.attempt { .type(short, into: .element(try $0.id("Web field"))) } == nil)
        #expect(try await web.webValue(expecting: short) == short)
        print("METRIC typing_web chars_per_second=\(Int(Double(short.count) / milliseconds(since: start) * 1000))")
    }

    @Test func tabIsARealKeyAndEndsAtAPassword() async throws {
        let desktop = MacDesktop(), stage = try await Stage("fields", in: desktop)
        try await stage.run("clear Plain")
        #expect(try await desktop.attempt { .type("one\ttwo", into: .element(try $0.id("Plain"))) } == nil)
        #expect(try await stage.value("Plain").seen == "one")
        #expect(try await stage.value("Slow").seen == "two")
        try await stage.run("clear Completing") // the password field comes next
        let error = try await desktop.attempt { .type("name\tsecret", into: .element(try $0.id("Completing"))) }
        guard case .partlyDone? = error else { Issue.record("\(String(describing: error))"); return }
        #expect(try await stage.value("Secret").shown == "")
    }

    @Test func typingAddsToWhatIsThere() async throws {
        let desktop = MacDesktop(), stage = try await Stage("fields", in: desktop)
        for (field, other) in [("Plain", "Slow"), ("Correcting", "Plain")] {
            try await stage.run("clear \(field)")
            #expect(try await desktop.attempt { .type("one", into: .element(try $0.id(field))) } == nil)
            try await stage.run("focus \(other)")
            #expect(try await desktop.attempt { .type(" two", into: .element(try $0.id(field))) } == nil)
            #expect(try await stage.value(field).seen == "one two")
        }
        let web = try await Stage("web", in: desktop)
        try await web.wait(for: "ready") { $0.kind == "web" }
        // Long enough for a click in the middle of the field to land in the middle of the text.
        let first = "the first of two parts of one text", second = ", and the second"
        #expect(try await desktop.attempt { .type(first, into: .element(try $0.id("Web field"))) } == nil)
        try await web.run("blur")
        #expect(try await desktop.attempt { .type(second, into: .element(try $0.id("Web field"))) } == nil)
        #expect(try await web.webValue(expecting: first + second) == first + second)
    }

    @Test func nativeTextIsNotAutoCorrected() async throws {
        let desktop = MacDesktop(), stage = try await Stage("fields", in: desktop), text = "teh \"quoted\" omw dont -- ok "
        try await stage.run("clear Correcting")
        #expect(try await desktop.attempt { .type(text, into: .element(try $0.id("Correcting"))) } == nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(try await stage.value("Correcting").seen == text)
    }

    @Test func passwordFieldsAreRefused() async throws {
        let desktop = MacDesktop(), stage = try await Stage("fields", in: desktop)
        try await stage.run("clear Plain")
        let actions: [@Sendable (ElementID) -> Action] = [{ .type("x", into: .element($0)) }, { .setValue($0, "x") }, { .click(.element($0)) }]
        for action in actions {
            #expect(try await desktop.attempt { action(try $0.id("Secret")) } == .secureInputActive)
        }
        try await stage.run("focus Secret")
        try await Task.sleep(for: .milliseconds(100))
        #expect(try await desktop.attempt { _ in .type("x") } != nil)
        #expect(try await desktop.attempt { _ in .key(.character("a"), modifiers: .command) } != nil)
        #expect(try await stage.value("Secret").shown == "")
        #expect(stage.records("event").filter { $0.words[1] == "keyDown" }.isEmpty)
    }

    @Test func settingAValueReplacesIt() async throws {
        let desktop = MacDesktop()
        do {
            let stage = try await Stage("fields", in: desktop)
            for (field, focused) in [("Plain", "Plain"), ("Plain", "Slow"), ("Correcting", "Plain")] {
                try await stage.run("clear \(focused)")
                for text in ["first", "second", ""] {
                    try await stage.run("focus \(focused)")
                    #expect(try await desktop.attempt { .setValue(try $0.id(field), text) } == nil)
                    // What it shows is not enough: the app has to have been told.
                    let told = try await stage.told(field, text), shown = try await stage.value(field).shown
                    #expect(told == text && shown == text, "\(field) with the focus on \(focused)")
                }
            }
        }
        let web = try await Stage("web", in: desktop)
        try await web.wait(for: "ready") { $0.kind == "web" }
        for text in ["first", "second", ""] {
            try await web.run("blur")
            #expect(try await desktop.attempt { .setValue(try $0.id("Web field"), text) } == nil)
            let value = try await web.webValue(expecting: text)
            #expect(value == text)
        }
    }
}
}
