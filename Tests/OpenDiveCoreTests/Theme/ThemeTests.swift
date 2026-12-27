import Foundation
@testable import OpenDiveCore
import Testing

@Suite struct ThemeTests {
    private static let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The theme's own file, as tweakcn serves it.
    private func original() throws -> [String: [String: String]] {
        struct File: Decodable { var cssVars: [String: [String: String]] }
        return try JSONDecoder().decode(File.self, from: Data(contentsOf: Self.root.appending(path: "Resources/Theme/t3-chat.json"))).cssVars
    }

    @Test(arguments: Theme.Mode.allCases) func everyNumberIsTheThemes(_ mode: Theme.Mode) throws {
        let all = try #require(try original()[mode.rawValue]), colors = all.filter { $0.value.hasPrefix("oklch") && $0.key != "shadow-color" }
        #expect(Set(colors.keys) == Set(Theme.Token.allCases.map(\.rawValue)))
        for token in Theme.Token.allCases {
            let numbers = try #require(colors[token.rawValue]).dropFirst(6).dropLast().split(separator: " ").compactMap { Double($0) }
            #expect(Theme.value(token, mode) == Theme.OKLCH(numbers[0], numbers[1], numbers[2]), "\(token)")
        }
        #expect(all["radius"] == "0.5rem" && Theme.Radius.large == 8)
    }

    /// What Chromium paints for the same words.
    @Test func theyLookAsInABrowser() {
        let seen: [(Theme.Token, Theme.Mode, Int)] = [
            (.background, .light, 0xFAF5FA), (.foreground, .light, 0x501854), (.primary, .light, 0xA84370), (.accent, .light, 0xF1C4E6), (.mutedForeground, .light, 0x834588), (.chart5, .light, 0xF4A462),
            (.background, .dark, 0x221D27), (.foreground, .dark, 0xD2C4DE), (.primary, .dark, 0xA3004C), (.popover, .dark, 0x100A0E), (.destructive, .dark, 0x301015), (.ring, .dark, 0xDB2777), (.sidebarPrimary, .dark, 0x1D4ED8),
        ]
        for (token, mode, hex) in seen {
            let c = Theme.color(token, mode), byte = { (v: Double) in Int((v * 255).rounded()) }
            #expect(byte(c.r) << 16 | byte(c.g) << 8 | byte(c.b) == hex, "\(token) \(mode)")
        }
    }

    @Test(arguments: Theme.Mode.allCases) func wordsAndSignsCanBeRead(_ mode: Theme.Mode) {
        func contrast(_ a: Theme.Token, _ b: Theme.Token) -> Double { Theme.color(a, mode).contrast(with: Theme.color(b, mode)) }
        func token(_ role: Theme.Role) -> Theme.Token { role.token(mode) }
        let words: [(Theme.Token, Theme.Token)] = [
            (.foreground, .background), (.cardForeground, .card), (.popoverForeground, .popover), (.primaryForeground, .primary), (.secondaryForeground, .secondary), (.accentForeground, .accent),
            (.mutedForeground, .background), (.mutedForeground, .card), (.mutedForeground, .popover), (.mutedForeground, .muted), (.sidebarForeground, .sidebar), (.sidebarAccentForeground, .sidebarAccent),
            (token(.link), .background), (token(.link), .card), (token(.link), .popover), (.destructiveForeground, .destructive),
        ]
        for (ink, ground) in words { #expect(contrast(ink, ground) >= 4.5, "\(ink) on \(ground)") }
        // WCAG asks 3 for signs.
        for (ink, ground) in [(Theme.Role.doneInk, Theme.Role.done), (.listeningInk, .listening), (.pausedInk, .paused), (.reviewInk, .review), (.failedInk, .failed)] {
            #expect(contrast(token(ink), token(ground)) >= 3, "\(ink)")
        }
        // The sign for stopping stands on a plain button.
        #expect(contrast(token(.failed), .secondary) >= 3)
        #expect(contrast(.ring, .background) >= 3 && contrast(.ring, .popover) >= 3)
    }

    /// Settings, setup and the main window. 4.5 to 1 for words, 3 to 1 for what shows a state.
    @Test(arguments: Theme.Mode.allCases, [false, true]) func ourWindowsCanBeRead(_ mode: Theme.Mode, _ isStrong: Bool) {
        func contrast(_ a: Pane, _ b: Pane) -> Double { a.color(mode, isStrong: isStrong).contrast(with: b.color(mode, isStrong: isStrong)) }
        for ground in [Pane.ground, .group, .side] {
            for ink in [Pane.ink, .second, .link, .warning] { #expect(contrast(ink, ground) >= (isStrong && ink != .warning ? 7 : 4.5), "\(ink) on \(ground)") }
            #expect(contrast(.control, ground) >= 3, "a switch on \(ground)")
        }
        #expect(contrast(.onFill, .fill) >= 4.5)
        #expect(contrast(.onFill, .control) >= 3 || isStrong && mode == .dark, "the knob of a switch")
        #expect(contrast(.fill, .side) >= 3, "the chosen page")
        if isStrong { #expect(contrast(.line, .ground) >= 3) }
    }

    /// It lies over other apps, so it has to look the same whatever mode ours is in.
    @Test func thePointerKeepsItsColor() {
        #expect(Theme.color(.agent, .light) == Theme.color(.agent, .dark))
        #expect(Theme.color(.agent, .light).contrast(with: Paint.light) >= 4.5)
    }

    @Test func theLogoStaysInsideItsTile() {
        // What is seen of a corner is the circle that rounds it.
        for (i, p) in Logo.pointer.enumerated() {
            func toward(_ q: Logo.Corner) -> (x: Double, y: Double) { let d = hypot(q.x - p.x, q.y - p.y); return ((q.x - p.x) / d, (q.y - p.y) / d) }
            let a = toward(Logo.pointer[(i + 3) % 4]), b = toward(Logo.pointer[(i + 1) % 4]), middle = (x: a.x + b.x, y: a.y + b.y), length = hypot(middle.x, middle.y)
            let away = p.radius / sin(acos(a.x * b.x + a.y * b.y) / 2)
            for c in [p.x + middle.x / length * away, p.y + middle.y / length * away] { #expect(c - p.radius > 0.14 && c + p.radius < 0.86, "corner \(i)") }
        }
        // It is under water with its tip and above it with both wings.
        #expect(Logo.pointer[0].y > Logo.water + 0.2 && Logo.pointer[1].y < Logo.water && Logo.pointer[3].y < Logo.water)
        #expect(Logo.wave.first!.x == 0 && Logo.wave.last!.x == 1 && Logo.wave.count == 7)
    }

    /// The owner chose one sign for everything. Two arrows in five drawings is what they had complained about.
    @Test func thereIsOneArrow() {
        /// Sides and radii in parts of the longest side: what is left when place, size and turn are taken away.
        func shape(_ c: [Logo.Corner]) -> [Double] {
            func side(_ i: Int, _ j: Int) -> Double { hypot(c[i].x - c[j].x, c[i].y - c[j].y) }
            let all = [side(0, 1), side(1, 2), side(2, 3), side(3, 0), side(0, 2), side(1, 3)] + c.map(\.radius), longest = all.max()!
            return all.map { $0 / longest }
        }
        func way(_ c: [Logo.Corner]) -> Double { atan2(c[0].y - c[2].y, c[0].x - c[2].x) }
        for other in [Logo.glyph, Logo.cursor] { for (a, b) in zip(shape(Logo.pointer), shape(other)) { #expect(abs(a - b) < 1e-9) } }
        // The sign in our windows dives the same way as the one on the tile. The one on the screen shows where it clicks.
        #expect(abs(way(Logo.pointer) - way(Logo.glyph)) < 1e-9)
        #expect(Logo.cursor[0].x == 0 && Logo.cursor[0].y == 0)
        #expect(Logo.cursor.dropFirst().allSatisfy { $0.x > 0 && $0.y > 0 })
        let all = Logo.bounds(Logo.glyph), cursor = Logo.bounds(Logo.cursor)
        #expect(abs(max(all.width, all.height) - 1) < 1e-9)
        #expect(abs(all.x + all.width / 2 - 0.5) < 1e-9)
        #expect(abs(all.y + all.height / 2 - 0.5) < 1e-9)
        // Its rounded tip may lie only a little beside the place it shows: two points at its size of 24.
        #expect(cursor.x > 0 && cursor.x * 24 < 2)
        #expect(cursor.y > 0 && cursor.y * 24 < 2)
        #expect(cursor.x + cursor.width < 1)
    }

    @Test func everyStateHasAMarkInTheMenuBar() {
        func sign(_ phase: SessionState.Phase, _ change: (inout SessionState) -> Void = { _ in }) -> Logo.Sign {
            var state = SessionState()
            state.phase = phase
            change(&state)
            return Logo.Sign(state)
        }
        #expect(sign(.idle) == .none)
        #expect(sign(.working) == .working)
        #expect(sign(.paused(.asked)) == .paused)
        #expect(sign(.listening) == .listening)
        #expect(sign(.failed("x")) == .needsYou)
        #expect(sign(.working) { $0.isRecording = true } == .recording)
        #expect(sign(.failed("x")) { $0.isRecording = true } == .recording)
    }

    @Test func thePersonChoosesLightOrDark() throws {
        #expect(Preferences().appearance == .system)
        for choice in Preferences.Appearance.allCases {
            var preferences = Preferences()
            preferences.appearance = choice
            #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(preferences)).appearance == choice)
        }
        // Written before there was a choice.
        #expect(try JSONDecoder().decode(Preferences.self, from: Data("{}".utf8)).appearance == .system)
    }
}
