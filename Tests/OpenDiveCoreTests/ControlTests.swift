import Foundation
import OpenDiveCore
import Testing

@Suite struct ControlTests {
    @Test func accessNeverClaimsMoreThanEveryProbeAgreesOn() {
        for trusted in [true, false] {
            for all in [true, false, nil] {
                for post in [true, false] {
                    let access = ControlAccess(trusted: trusted, trustedForAll: all, canPost: post)
                    #expect((access == .full) == (trusted && all != false && post), "\(trusted) \(String(describing: all)) \(post)")
                    #expect((access == .none) == !trusted)
                }
            }
        }
        #expect(ControlAccess(trusted: true, trustedForAll: false, canPost: false) == .scoped)
        // Granted a moment ago: the posting answer is only refreshed by a relaunch.
        #expect(ControlAccess(trusted: true, trustedForAll: true, canPost: false) == .unknown)
        #expect(ControlAccess(trusted: true, trustedForAll: nil, canPost: false) == .unknown)
    }

    static func joined(_ units: [TypingUnit]) -> String {
        units.map { if case .text(let s) = $0 { s } else if $0 == .key(.enter) { "\n" } else { "\t" } }.joined()
    }

    @Test func typingUnitsKeepEveryCharacterWhole() {
        let family = "👩‍👩‍👧‍👦", text = "Héllo " + String(repeating: family, count: 5) + "\tcafe\u{301} 你好\nend"
        let units = TypingUnit.split(text)
        #expect(Self.joined(units) == text)
        for case .text(let s) in units { #expect((1...16).contains(s.utf16.count)) }
        #expect(units.compactMap { if case .text(let s) = $0 { s.count } else { nil } }.reduce(0, +) == text.count - 2, "a character was cut")
        #expect(TypingUnit.split("a\r\nb") == [.text("a"), .key(.enter), .text("b")])
        #expect(TypingUnit.split("a\tb\nc", keepsBreaks: true) == [.text("a\tb\nc")])
        #expect(TypingUnit.split("") == [])
    }

    @Test func aCharacterLongerThanAnEventIsStillSentInFull() {
        let pile = "a" + String(repeating: "\u{301}", count: 40)
        #expect(pile.count == 1)
        let units = TypingUnit.split("x" + pile + "y")
        #expect(Self.joined(units) == "x" + pile + "y")
        for case .text(let s) in units { #expect(s.utf16.count <= 16) }
    }

    static func app(_ names: String..., id: String) -> AppCandidate { AppCandidate(names: names, bundleID: id, url: URL(filePath: "/Applications/\(names[0]).app")) }

    @Test func appsAreFoundByExactNameThenByAUniqueLooseOne() {
        let notes = Self.app("Notes", "Notizen", id: "com.apple.Notes"), upper = Self.app("NOTES", id: "com.example.other")
        let safari = Self.app("Safari", id: "com.apple.Safari"), apps = [upper, notes, safari, notes]
        #expect(AppCandidate.find("Notes", in: apps) == .one(notes))
        #expect(AppCandidate.find("Notes.app", in: apps) == .one(notes))
        #expect(AppCandidate.find("com.apple.Safari", in: apps) == .one(safari))
        #expect(AppCandidate.find("safari", in: apps) == .one(safari))
        #expect(AppCandidate.find("notizen", in: apps) == .one(notes))
        #expect(AppCandidate.find("notes", in: apps) == .several(["com.example.other", "com.apple.Notes"]))
        #expect(AppCandidate.find("Note", in: apps) == .none, "part of a name is a guess")
        let fake = Self.app("Notes", id: "com.evil.notes")
        #expect(AppCandidate.find("Notes", in: [fake] + apps) == .several(["com.evil.notes", "com.apple.Notes"]))
        #expect(AppCandidate.find("com.apple.Notes", in: [fake] + apps) == .one(notes))
    }

    /// As people say it, and as a recognizer writes it down.
    @Test func appsAreFoundAsTheyAreSaid() {
        let names = ["Google Chrome", "Visual Studio Code", "System Settings", "TextEdit", "Safari", "Microsoft Word", "Microsoft Excel", "Mail", "Maps", "Calculator", "Calendar", "Activity Monitor", "1Password", "Passwords", "Photo Booth", "Photos",
                     "GarageBand", "QuickTime Player", "Slack"]
        let apps = names.map { Self.app($0, id: "id." + $0.filter(\.isLetter)) }
        func found(_ said: String) -> String? { if case .one(let app) = AppCandidate.find(said, in: apps) { app.names[0] } else { nil } }
        for (said, name) in [("chrome", "Google Chrome"), ("VS Code", "Visual Studio Code"), ("vscode", "Visual Studio Code"), ("text edit", "TextEdit"), ("settings", "System Settings"), ("System Preferences", "System Settings"),
                             ("word", "Microsoft Word"), ("safary", "Safari"), ("Calcualtor", "Calculator"), ("Garage Band", "GarageBand"), ("quicktime", "QuickTime Player"), ("photo booth", "Photo Booth"), ("photos", "Photos"), ("mail", "Mail")] {
            #expect(found(said) == name, "\(said)")
        }
        // Too far, too short, or more than one.
        for said in ["microsoft", "maip", "calc", "note", "studio code two", "passwrds", "1passwort", "password", "", "a"] { #expect(found(said) == nil, "\(said)") }
        #expect(AppCandidate.find("microsoft", in: apps) == .several(["id.MicrosoftWord", "id.MicrosoftExcel"]), "that is for the person to say")
    }
}
