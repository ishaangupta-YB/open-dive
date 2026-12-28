import Foundation
import OpenDiveCore
import Testing
@testable import OpenDiveModels

@Suite struct EffectWordsTests {
    /// Every format tells the model what was hit, in its own kind of tool result.
    @Test func whatWasHitReachesTheModel() throws {
        let screen = Snapshot(generation: 1, app: AppInfo(bundleID: "a", name: "A"), elements: [UIElement(id: ElementID(generation: 1, index: 0), role: "Button", label: "Refresh")])
        let click = Action.click(.element(screen.elements[0].id)), effect = Effect(hit: #"Button "Refresh""#, changes: [#"text "Refreshed." appeared"#], isCertain: false)
        let exchange = Exchange.list(from: [.user("print"), .observation(screen), .result(click, .changed(effect)), .result(click, .verified), .observation(screen)])[0]
        var answers = Answers(exchange)
        let answer = answers.answer([.action(click), .action(click)])
        #expect(answer.text == #"Clicked Button "Refresh". Changed: text "Refreshed." appeared."# && !answer.isError && answer.wasApproved)
        var one = Answers(exchange)
        #expect(!one.answer([.action(click)]).text.contains("Done"))
        #expect(exchange.retold.contains(#"Changed: text "Refreshed." appeared."#))
    }

    /// A plan somebody signed in to has no key either, and the bar must not say that nothing is being sent.
    @Test func aProviderWithoutAKeyIsNotThereforeOnThisMac() {
        #expect(!Provider(id: "plan", name: "A plan", format: .openAI, url: "https://example.com").isLocal)
        #expect(Set(Provider.all.filter(\.isLocal).map(\.id)) == ["ollama", "lmstudio", "llamacpp"])
        for p in Provider.all where p.isLocal { #expect(URL(string: p.url)?.host == "127.0.0.1", "\(p.id)") }
        for p in Provider.all where !p.isLocal { #expect(p.url.hasPrefix("https://"), "\(p.id)") }
    }

    /// What may keep everything it is sent is for our tests, and nobody can choose it.
    @Test func theSourceForTestsIsNotOffered() {
        #expect(Provider.named("sybil") != nil && !Provider.all.contains { $0.id == "sybil" } && !ProviderFacts.all.contains { $0.providers.contains("sybil") })
        #expect(Preferences().model.hasPrefix("openrouter:") && Preferences().strongerModel?.hasPrefix("sybil") != true)
    }
}
