import Foundation
@testable import OpenDiveMac
import OpenDiveModels
import Testing

/// Needs no screen and no account.
@Suite(.timeLimit(.minutes(1))) struct SignInListenerTests {
    struct EmptyVault: KeyVault {
        func read(_ account: String) -> String? { nil }
        func write(_ value: String, for account: String) {}
        func delete(_ account: String) {}
    }

    @Test(arguments: [SignInBrowser.system, .chrome])
    func theChosenBrowserGetsOnlyTheAuthorizationPage(_ browser: SignInBrowser) async throws {
        let plan = ChatGPTAccount(vault: EmptyVault())
        await #expect(throws: PlanProblem.browserUnavailable) {
            try await plan.signIn(using: browser) { signIn, chosen in
                #expect(chosen == browser)
                #expect(signIn.page.host == "auth.openai.com" && signIn.page.scheme == "https")
                #expect(signIn.redirect.hasPrefix("http://127.0.0.1:"))
                return false
            }
        }
        #expect(await !plan.isSignedIn)
    }

    @Test func theAnswerOfTheBrowserArrives() async throws {
        let listener = try await SignInListener(), base = "http://127.0.0.1:\(listener.port)"
        async let answer = listener.answer(within: .seconds(20))
        // A browser asks for more than that, and others may knock.
        let (_, icon) = try await URLSession.shared.data(from: URL(string: base + "/favicon.ico")!)
        #expect((icon as? HTTPURLResponse)?.statusCode == 404)
        let (page, reply) = try await URLSession.shared.data(from: URL(string: base + "/auth/callback?code=c&state=s")!)
        #expect((reply as? HTTPURLResponse)?.statusCode == 200 && !String(decoding: page, as: UTF8.self).contains("code=c"))
        #expect(try await answer.absoluteString == base + "/auth/callback?code=c&state=s")
        // Nobody listens there any more.
        await #expect(throws: (any Error).self) { try await URLSession.shared.data(from: URL(string: base + "/auth/callback?code=d&state=s")!) }
    }

    @Test func aBlockedCallbackIsNotReportedAsARefusal() async throws {
        let listener = try await SignInListener()
        do {
            _ = try await listener.answer(within: .milliseconds(50))
            Issue.record("No browser returned an answer")
        } catch let problem as PlanProblem {
            #expect(problem != .declined && problem.description.contains("browser"))
        }
    }

    @Test func cancellingWhileWaitingDoesNotReportARefusal() async throws {
        let listener = try await SignInListener()
        let waiting = Task { try await listener.answer() }
        waiting.cancel()
        await #expect(throws: CancellationError.self) { try await waiting.value }
    }

    @Test func onlyAnAnswerCounts() {
        func read(_ s: String) -> String? { SignInListener.address(in: Data(s.utf8), port: 9)?.absoluteString }
        #expect(read("GET /auth/callback?state=s HTTP/1.1\r\nHost: x\r\n") == "http://127.0.0.1:9/auth/callback?state=s")
        for bad in ["POST /auth/callback?state=s HTTP/1.1", "GET /auth/callbackx?state=s HTTP/1.1", "GET http://evil.example/auth/callback?state=s HTTP/1.1", "GET /auth/callback?a b HTTP/1.1", ""] { #expect(read(bad) == nil) }
    }
}
