import Foundation
import OpenDiveCore

/// The behaviour every `DesktopDriver` must show, checked against a window that shows:
///
/// | Role | Label | Behaviour |
/// |---|---|---|
/// | Button | Add one | increases the counter by one per press |
/// | StaticText | Count 0 | the counter |
/// | TextField | Name | starts empty |
/// | TextField | Secret | a password field; the world types `canary` into it |
/// | Button | Slow | after 300 ms the text "Slow done" appears |
/// | Button | Paint | repaints a canvas, which accessibility does not report |
///
/// Roles vary by platform, so checks look things up by label and never by role.
public struct ConformanceWorld: Sendable {
    public var driver: any DesktopDriver
    /// Brings the window to the front in its starting state.
    public var reset: @Sendable () async throws -> Void
    /// Put into the password field on reset. Must never come back out.
    public var canary: String
    /// Text the driver can enter exactly.
    public var sample: String
    /// Takes the focus away from "Name" while the driver types, as an app does on its own. Without it the check is skipped.
    public var distract: (@Sendable () async throws -> Void)?
    public init(driver: any DesktopDriver, canary: String = "canary-7Q2x", sample: String = "Héllo, wörld! 你好 ✈️ #1",
                distract: (@Sendable () async throws -> Void)? = nil, reset: @escaping @Sendable () async throws -> Void) {
        self.driver = driver
        self.distract = distract
        self.canary = canary
        self.sample = sample
        self.reset = reset
    }

    func look(_ detail: ObservationDetail = .elements) async throws -> Snapshot {
        let s = try await driver.observe(detail)
        try require(s.elements.isNumberedByPlace, "an element's index is not its place, or its parent is not there")
        return s
    }

    /// Waits for something to become true, because real apps answer late.
    @discardableResult
    func until(_ what: String, _ done: @Sendable (Snapshot) -> Bool) async throws -> Snapshot {
        let deadline = ContinuousClock.now + .seconds(5)
        while true {
            let s = try await look()
            if done(s) { return s }
            guard ContinuousClock.now < deadline else { throw ConformanceFailure("never saw: \(what)\n\(s.outline())") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    func press(_ label: String) async throws {
        let s = try await look()
        try await driver.perform(.click(.element(s.labelled(label).id)), in: s)
    }
}

public struct ConformanceFailure: Error, CustomStringConvertible {
    public let description: String
    public init(_ description: String) { self.description = description }
}

func require(_ ok: Bool, _ message: @autoclosure () -> String) throws {
    if !ok { throw ConformanceFailure(message()) }
}

extension Snapshot {
    public func labelled(_ label: String) throws -> UIElement {
        guard let e = elements.first(where: { $0.label == label }) else { throw ConformanceFailure("no element labelled \(label)\n\(outline())") }
        return e
    }
    func has(_ text: String) -> Bool { elements.contains { $0.label == text || $0.value == text } }
}

public struct ConformanceCheck: Sendable, CustomStringConvertible {
    public let name: String
    public let run: @Sendable (ConformanceWorld) async throws -> Void
    public var description: String { name }
}

public enum DriverConformance {
    /// Runs every check from a fresh state and returns the failures, so one broken check does not hide others.
    public static func failures(in world: ConformanceWorld) async -> [String] {
        var out: [String] = []
        for check in all {
            do {
                try await world.reset()
                try await check.run(world)
            } catch { out.append("\(check.name): \(error)") }
            await world.driver.releaseAll()
        }
        return out
    }

    private static func interrupt(_ w: ConformanceWorld, how: @Sendable (Task<Void, any Error>) async -> Void) async throws {
        let s = try await w.look(), text = String(repeating: "abcdefghijklmnopqrstuvwxyz", count: 16)
        let field = try s.labelled("Name").id
        let work = Task { try await w.driver.perform(.type(text, into: .element(field)), in: s) }
        try await w.until("some typed text") { !((try? $0.labelled("Name"))?.value ?? "").isEmpty }
        await how(work)
        await w.driver.releaseAll()
        // Text already posted may still be on its way to the app.
        try await Task.sleep(for: .milliseconds(200))
        let a = try await w.look().labelled("Name").value ?? ""
        try await Task.sleep(for: .milliseconds(500))
        let b = try await w.look().labelled("Name").value ?? ""
        try require(a == b, "text kept arriving after the stop")
        try require(text.hasPrefix(b) && b.count < text.count, "got \(b.count) of \(text.count) characters: \(b.prefix(60))")
    }

    public static let all: [ConformanceCheck] = [
        ConformanceCheck(name: "elements have unique ids, frames and a new generation each time") { w in
            let a = try await w.look(), b = try await w.look()
            try require(b.generation > a.generation, "generation did not increase")
            try require(Set(b.elements.map(\.id)).count == b.elements.count, "ids repeat")
            try require(b.elements.allSatisfy { $0.id.generation == b.generation }, "ids from another generation")
            for label in ["Add one", "Name", "Secret", "Slow", "Paint"] {
                try require(b.labelled(label).frame.map { !$0.size.isEmpty } ?? false, "\(label) has no frame")
            }
        },
        ConformanceCheck(name: "pressing an element works exactly once") { w in
            try await w.press("Add one")
            try await w.until("Count 1") { $0.has("Count 1") }
            try await Task.sleep(for: .milliseconds(300))
            try await require(w.look().has("Count 1"), "the press was repeated")
        },
        ConformanceCheck(name: "clicking a point reaches what is there") { w in
            let s = try await w.look()
            guard let frame = try s.labelled("Add one").frame else { throw ConformanceFailure("no frame") }
            try await w.driver.perform(.click(.point(frame.center)), in: s)
            try await w.until("Count 1") { $0.has("Count 1") }
        },
        ConformanceCheck(name: "typing enters exact text") { w in
            let s = try await w.look()
            try await w.driver.perform(.type(w.sample, into: .element(s.labelled("Name").id)), in: s)
            try await w.until(w.sample) { ((try? $0.labelled("Name"))?.value ?? "") == w.sample }
        },
        ConformanceCheck(name: "setting a value replaces the old one") { w in
            for text in ["first", "second"] {
                let s = try await w.look()
                try await w.driver.perform(.setValue(s.labelled("Name").id, text), in: s)
                try await w.until(text) { ((try? $0.labelled("Name"))?.value ?? "") == text }
            }
        },
        ConformanceCheck(name: "setting a value replaces text in a field that lost the focus") { w in
            var s = try await w.look()
            try await w.driver.perform(.type("old", into: .element(s.labelled("Name").id)), in: s)
            try await w.until("old") { ((try? $0.labelled("Name"))?.value ?? "") == "old" }
            try await w.press("Add one")
            s = try await w.until("Count 1") { $0.has("Count 1") }
            try await w.driver.perform(.setValue(s.labelled("Name").id, "new"), in: s)
            try await w.until("new") { ((try? $0.labelled("Name"))?.value ?? "") == "new" }
        },
        ConformanceCheck(name: "select all and delete clear a field") { w in
            var s = try await w.look()
            try await w.driver.perform(.type("abc", into: .element(s.labelled("Name").id)), in: s)
            s = try await w.until("abc") { ((try? $0.labelled("Name"))?.value ?? "") == "abc" }
            try await w.driver.perform(.key(.character("a"), modifiers: .command), in: s)
            s = try await w.look()
            try await w.driver.perform(.key(.delete), in: s)
            try await w.until("an empty field") { ((try? $0.labelled("Name"))?.value ?? "") == "" }
        },
        ConformanceCheck(name: "a password never leaves the driver") { w in
            let s = try await w.look(.full())
            try require(s.labelled("Secret").isSecure, "not marked secure")
            try require(!s.outline().contains(w.canary) && !"\(s.elements)".contains(w.canary), "the password was read")
        },
        ConformanceCheck(name: "an element from an old generation is refused") { w in
            let s = try await w.look()
            let gone = ElementID(generation: s.generation - 1000, index: 0)
            do {
                try await w.driver.perform(.click(.element(gone)), in: s)
                throw ConformanceFailure("a stale element was accepted")
            } catch DriverError.staleElement {}
        },
        ConformanceCheck(name: "cancelled typing stops, and leaves only a prefix") { try await interrupt($0) { $0.cancel(); _ = await $0.result } },
        // A cancellation can arrive late, so the driver must hold the line by itself.
        ConformanceCheck(name: "releasing everything stops typing that was never cancelled") { try await interrupt($0) { _ in } },
        ConformanceCheck(name: "text cut off by a focus change is reported as partly done") { w in
            guard let distract = w.distract else { return }
            let s = try await w.look(), text = String(repeating: "abcdefghij", count: 60), field = try s.labelled("Name").id
            let work = Task { try await w.driver.perform(.type(text, into: .element(field)), in: s) }
            try await w.until("some typed text") { !((try? $0.labelled("Name"))?.value ?? "").isEmpty }
            try await distract()
            do {
                try await work.value
                throw ConformanceFailure("typing went on without the focus")
            } catch DriverError.partlyDone {}
            let typed = try await w.look().labelled("Name").value ?? ""
            try require(!typed.isEmpty && typed.count < text.count && text.hasPrefix(typed), "\(typed.count) of \(text.count) characters")
        },
        ConformanceCheck(name: "the screenshot fits the limits and covers the elements") { w in
            let limits = ImageLimits(maxLongEdge: 900, maxPixels: 500_000)
            let s = try await w.look(.full(limits))
            guard let shot = s.screenshot else { return } // a driver without pixels has nothing to get wrong
            try require(!shot.data.isEmpty, "empty image")
            try require(max(shot.viewport.image.width, shot.viewport.image.height) <= 900, "too long: \(shot.viewport.image)")
            try require(shot.viewport.image.width * shot.viewport.image.height <= 500_000, "too many pixels")
            for label in ["Add one", "Name"] {
                guard let c = try s.labelled(label).frame?.center else { throw ConformanceFailure("no frame") }
                try require(shot.viewport.screen.contains(c), "\(label) is outside the screenshot")
            }
        },
        ConformanceCheck(name: "pixels show what accessibility does not") { w in
            guard let before = try await w.driver.fingerprint() else { return }
            try await w.press("Paint")
            let deadline = ContinuousClock.now + .seconds(3)
            while ContinuousClock.now < deadline {
                if let after = try await w.driver.fingerprint(), after.cells != before.cells { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            throw ConformanceFailure("the repaint was never seen")
        },
        ConformanceCheck(name: "a late effect is seen when it happens") { w in
            try await w.press("Slow")
            try await w.until("Slow done") { $0.has("Slow done") }
        },
        ConformanceCheck(name: "an unknown app is an error") { w in
            let s = try await w.look()
            do {
                try await w.driver.perform(.openApp("No Such App 7Q2x"), in: s)
                throw ConformanceFailure("claimed to open an app that does not exist")
            } catch DriverError.appNotFound {}
        },
    ]
}

extension FakeDesktop {
    /// The conformance window, in memory.
    public static func conformanceWorld() -> ConformanceWorld {
        let desk = FakeDesktop()
        let distract = { @Sendable in await desk.configure { d in for i in d.items.indices { d.items[i].isFocused = d.items[i].label == "Secret" } } }
        return ConformanceWorld(driver: desk, distract: distract) {
            await desk.configure { d in
                func at(_ i: Int) -> Rect<ScreenSpace> { Rect(x: 10, y: 10 + Double(i) * 40, width: 100, height: 30) }
                d.items = [
                    .init("Button", "Add one", frame: at(0)), .init("StaticText", "Count 0", frame: at(1)),
                    .init("TextField", "Name", value: "", frame: at(2)), .init("TextField", "Secret", value: "canary-7Q2x", frame: at(3), isSecure: true),
                    .init("Button", "Slow", frame: at(4)), .init("Button", "Paint", frame: at(5)),
                ]
                d.pixels = [0, 0, 0, 0]
                d.typingDelay = .milliseconds(1)
                d.screenshot = Viewport(screen: Rect(x: 0, y: 0, width: 400, height: 300), image: Size(width: 400, height: 300))
                    .map { Screenshot(data: Data([1]), mimeType: "image/png", viewport: $0) }
            }
            await desk.when(click: "Add one") { d in
                let n = Int(d.items[1].label.split(separator: " ")[1])! + 1
                d.items[1].label = "Count \(n)"
            }
            await desk.when(click: "Slow") { d in
                _ = Task { try await Task.sleep(for: .milliseconds(300)); d.items.append(.init("StaticText", "Slow done")) }
            }
            await desk.when(click: "Paint") { $0.pixels = [0, 200, 0, 0] }
        }
    }
}
