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
