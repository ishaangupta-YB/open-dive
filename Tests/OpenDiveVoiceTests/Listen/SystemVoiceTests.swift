import Testing
@testable import OpenDiveVoice

@Suite struct SystemVoiceTests {
    /// The voices of the test Mac, and what a person may have downloaded besides.
    static let plain = [
        SystemVoice(id: "com.apple.speech.synthesis.voice.Bells", name: "Bells", language: "en-US", isNovelty: true),
        SystemVoice(id: "com.apple.eloquence.en-US.Eddy", name: "Eddy", language: "en-US"), SystemVoice(id: "com.apple.speech.synthesis.voice.Fred", name: "Fred", language: "en-US"),
        SystemVoice(id: "com.apple.voice.compact.en-GB.Daniel", name: "Daniel", language: "en-GB"), SystemVoice(id: "com.apple.voice.compact.en-US.Samantha", name: "Samantha", language: "en-US"),
        SystemVoice(id: "com.apple.voice.compact.de-DE.Anna", name: "Anna", language: "de-DE"),
    ]

    @Test func theBestInstalledOneSpeaks() {
        #expect(SystemVoice.choice(Self.plain, for: "en-US", wanted: nil)?.name == "Samantha" && SystemVoice.lacksGoodOne(Self.plain, for: "en-US"))
        let good = Self.plain + [SystemVoice(id: "e", name: "Zoe (Enhanced)", language: "en-US", quality: .enhanced), SystemVoice(id: "p", name: "Serena (Premium)", language: "en-GB", quality: .premium)]
        #expect(SystemVoice.choice(good, for: "en_US", wanted: nil)?.id == "p", "quality counts more than the accent")
        #expect(!SystemVoice.lacksGoodOne(good, for: "en-US"))
        #expect(SystemVoice.choice(good, for: "de-DE", wanted: nil)?.name == "Anna")
        #expect(SystemVoice.ranked(good, for: "en-IN").map(\.name) == ["Serena (Premium)", "Zoe (Enhanced)", "Samantha", "Daniel"])
    }
    @Test func theirChoiceCountsAsLongAsItIsThere() {
        #expect(SystemVoice.choice(Self.plain, for: "en-US", wanted: "com.apple.speech.synthesis.voice.Bells")?.name == "Bells")
        #expect(SystemVoice.choice(Self.plain, for: "en-US", wanted: "gone")?.name == "Samantha")
        #expect(SystemVoice.choice([], for: "en-US", wanted: nil) == nil)
    }
    @Test func aListOfNamesIsShort() {
        #expect(LikelyNames.list(["Mail", "mail", "Go", "Visual Studio Code", "One two three four", "123456", "Figma\u{200B}"]) == ["Mail", "Visual Studio Code", "Figma"])
        #expect(LikelyNames.list((0..<99).map { "Name \($0)" }).count == LikelyNames.most)
    }
}
