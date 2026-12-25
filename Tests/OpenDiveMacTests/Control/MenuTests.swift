import OpenDiveCore
import OpenDiveMac
import Testing

extension Live { @Suite struct MenuTests {
    @Test func aPopUpTakesTheNameOfAnEntry() async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        for name in ["Green", "Blue", "Red"] {
            let mark = stage.mark
            #expect(try await desktop.attempt { .setValue(try $0.id("Colour"), name) } == nil)
            try await stage.wait(for: "the choice", since: mark) { $0.kind == "picked" && $0.words.first == name }
            #expect(try await desktop.sees("Colour").labelled("Colour").value == name)
        }
        // A name it does not have changes nothing, says which there are, and leaves no menu open.
        let mark = stage.mark, refusal = try await desktop.attempt { .setValue(try $0.id("Colour"), "green") }
        guard case .unsupported(let why)? = refusal else { Issue.record("\(String(describing: refusal))"); return }
        #expect(why.contains("Red, Green, Blue"))
        #expect(try await desktop.attempt { .click(.element(try $0.id("Bystander"))) } == nil)
        try await stage.wait(for: "the next press", since: mark) { $0.kind == "pressed" }
        #expect(stage.records("picked", since: mark).isEmpty)
    }

    @Test func soDoesOneOnAWebPage() async throws {
        let desktop = MacDesktop(), stage = try await Stage("web", in: desktop)
        for name in ["Large", "Medium"] {
            _ = try await desktop.sees("Size")
            let mark = stage.mark
            #expect(try await desktop.attempt { .setValue(try $0.id("Size"), name) } == nil)
            try await stage.wait(for: "the choice", since: mark) { $0.kind == "web" && $0.text(0) == "picked \(name)" }
        }
    }

    /// The slower paces show the pointer on its way, and arrive at the same place.
    @Test(arguments: Preferences.Pace.allCases) func everyPaceArrives(pace: Preferences.Pace) async throws {
        let desktop = MacDesktop(), stage = try await Stage("controls", in: desktop)
        var preferences = Preferences()
        preferences.pace = pace
        await desktop.apply(preferences)
        try await stage.run("reset")
        #expect(try await desktop.attempt { .hover(.element(try $0.id("Volume"))) } == nil)
        let mark = stage.mark, start = ContinuousClock.now
        #expect(try await desktop.attempt { .click(.element(try $0.id("Pad"))) } == nil)
        print("METRIC pace \(pace) click_ms=\((ContinuousClock.now - start) / .milliseconds(1))")
        try await stage.wait(for: "the click", since: mark) { $0.kind == "pad" && $0.words[0] == "up" }
        #expect(stage.records("pad", since: mark).first?.words.suffix(2) == ["100", "60"])
    }
} }
