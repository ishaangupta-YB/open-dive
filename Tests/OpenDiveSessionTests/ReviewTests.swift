import Foundation
import OpenDiveCore
import OpenDiveModels
import OpenDiveTestKit
import Synchronization
import Testing
@testable import OpenDiveSession

/// Found by the review of P2-D.
@Suite(.timeLimit(.minutes(1))) struct ReviewTests {
    static let page = LiveSessionTests.page
    static let still = SteeringTests.still, send = SteeringTests.send

    /// It closed the lock file twice, and by the second time the number could belong to somebody's connection.
    @Test func aRefusedSecondSessionClosesNothingOfOthers() throws {
        let folder = PrivateFolder(url: MemoryTests.folder())
        let first = try SessionLock(in: folder)
        let isOver = Mutex(false), lost = Mutex(0), done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            while !isOver.withLock({ $0 }) {
                let file = open("/dev/null", O_RDONLY | O_CLOEXEC)
                for _ in 0..<20 { sched_yield() }
                if close(file) != 0 { lost.withLock { $0 += 1 } }
            }
            done.signal()
        }
        for _ in 0..<20_000 { #expect(throws: PrivateFolder.Failure.self) { try SessionLock(in: folder) } }
        isOver.withLock { $0 = true }
        done.wait()
        #expect(lost.withLock { $0 } == 0)
        withExtendedLifetime(first) {}
    }

    /// A stop takes a moment, and "forget" may be said in it.
    @Test func whatIsForgottenDuringAStopStaysForgotten() async {
        let folder = MemoryTests.folder()
        let bench = Bench([Self.still], driver: SluggishDesk(Timeline()), folder: folder)
        await bench.session.send(.submit("sort my files"))
        await bench.until { $0.sendingTo != nil }
        async let stopped: Void = bench.session.send(.stop)
        await bench.until { $0.label == "Stopping" }
        await bench.session.send(.forget)
        await stopped
        #expect(!FileManager.default.fileExists(atPath: folder.path + "/memory.json"))
    }

    @Test func forgettingLeavesNoHalfWrittenFile() throws {
        let folder = PrivateFolder(url: MemoryTests.folder())
        try folder.make()
        try folder.write(Data("old".utf8), to: Memory.file)
        try Data("cut off by a crash".utf8).write(to: folder.url.appending(path: Memory.file + ".new"))
        try folder.remove(Memory.file)
        #expect(folder.names(in: "").isEmpty)
    }

    /// Somebody who dictates a lot, and corrects it twice, says more than the note is long.
    @Test func theNewestTaskIsRememberedHoweverLong() throws {
        var memory = Memory()
        let long = String(repeating: "word ", count: 100)
        memory.keep(.init(id: UUID(), date: Date(), said: ["the first"], ending: "Done"))
        memory.keep(.init(id: UUID(), date: Date(), said: Array(repeating: "the second " + long, count: 6), did: Array(repeating: long, count: 12), ending: long))
        let note = try #require(memory.note)
        #expect(note.contains("the second") && note.count < 5000)
    }

    /// The log must not claim a yes that nobody gave.
    @Test func aQuestionTakenBackIsNoAgreement() async {
        let bench = Bench([Self.send, { h in [.action(.type("a", into: h.find("Body")))] }, finish("ok")], items: Self.page)
        await bench.session.send(.submit("send it"))
        await bench.until { $0.phase == .review }
        await bench.session.send(.submit("no, write something"))
        await bench.until { !$0.hasTask }
        #expect(await bench.session.records().map(\.outcome) == ["Done: ok", "Done"])
    }

    /// The hand is left alone after the person did something, and not when the agent goes on by itself.
    @Test func whoGoesOnByItselfWatchesTheHandAtOnce() async {
        var timing = Bench.quick
        timing.handLeaves = .milliseconds(200)
        let bench = Bench([Self.still, Self.still], timing: timing) { $0.resume = .automatic }
        await bench.session.send(.submit("x"))
        await bench.until { $0.sendingTo != nil }
        try? await Task.sleep(for: .milliseconds(250))
        bench.watcher.signal(.pause)
        await bench.until { $0.phase == .paused(.takeover) }
        bench.watcher.state.withLock { $0.mayResume = true }
        await bench.until { $0.phase == .working && $0.sendingTo != nil }
        bench.watcher.state.withLock { $0.mayResume = false }
        bench.watcher.signal(.pause)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(bench.last.phase == .paused(.takeover))
        await bench.session.send(.stop)
    }

    @Test func aTaskFromTheQueueWatchesTheHandAtOnce() async {
        var timing = Bench.quick
        timing.handLeaves = .milliseconds(200)
        let bench = Bench([Self.still, { _ in try await Task.sleep(for: .milliseconds(300)); return [.finished(summary: "1")] }, Self.still], timing: timing)
        await bench.session.send(.submit("first"))
        await bench.until { $0.sendingTo != nil }
        await bench.session.send(.enqueue("second"))
        await bench.session.send(.submit("go"))
        await bench.until { $0.instruction == "second" && $0.sendingTo != nil }
        bench.watcher.signal(.pause)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(bench.last.phase == .paused(.takeover))
        await bench.session.send(.stop)
    }

    /// Whatever is said just as a task ends is heard, by it or as the next one.
    @Test func nothingSaidAtTheEndIsLost() async {
        var lost = 0
        for i in 0..<1000 {
            let bench = Bench(driver: SlowDesk(Timeline(), seed: UInt64(i))) { $0.logDays = 0 }
            let model = bench.model([finish("1"), finish("2"), finish("3"), finish("4")])
            await bench.session.send(.submit("one"))
            while model.calls.isEmpty { await Task.yield() }
            for _ in 0..<(i % 60) { await Task.yield() }
            await bench.session.send(.submit("two"))
            // Between the end of one and the beginning of the next the thread may sleep for a while, so the state says little.
            var looks = 0
            while !model.calls.contains(where: { $0.userWords.contains("two") }), looks < 2_000 { looks += 1; try? await Task.sleep(for: .milliseconds(1)) }
            if looks == 2_000 { lost += 1 }
            await bench.until { !$0.hasTask }
        }
        #expect(lost == 0)
    }

    /// Taken back during a pause: then nobody looks whether it could go on.
    @Test func withoutConsentNobodyLooksWhetherToGoOn() async {
        let bench = Bench([Self.still]) { $0.resume = .automatic }
        await bench.session.send(.submit("x"))
        await bench.until { $0.sendingTo != nil }
        bench.watcher.signal(.pause)
        await bench.until { $0.phase == .paused(.takeover) }
        let looks = await bench.desk.observations
        bench.shelf.choices.withLock { $0.consent = nil }
        bench.watcher.state.withLock { $0.mayResume = true }
        try? await Task.sleep(for: .milliseconds(60))
        #expect(await bench.desk.observations == looks)
        #expect(bench.last.phase == .paused(.takeover))
        await bench.session.send(.stop)
    }

    @Test(arguments: [
        ("my password is: hunter2", "my password is: [hidden]"), ("the password for the router is hunter2, thanks", "the password for the router is [hidden] thanks"), ("password for the bank: Sommer", "password for the bank: [hidden]"),
        ("mein Passwort lautet Sommer", "mein Passwort lautet [hidden]"), ("password „Sommer Regen“ please", "password „Sommer Regen“ please"), ("password: „Sommer Regen“ please", "password: [hidden] please"),
        ("пароль: qwerty", "пароль: [hidden]"), ("мой пароль qwerty12", "мой пароль [hidden]"), ("hasło: tajne", "hasło: [hidden]"), ("wachtwoord is geheim", "wachtwoord is [hidden]"), ("şifre: gizli", "şifre: [hidden]"),
        ("lösenord: hemligt", "lösenord: [hidden]"), ("كلمة المرور: secret", "كلمة المرور: [hidden]"), ("पासवर्ड: gupt", "पासवर्ड: [hidden]"), ("pw: hunter2", "pw: [hidden]"),
        ("我的密码是hunter2，谢谢", "我的密码是[hidden]，谢谢"), ("パスワードは hunter2", "パスワードは [hidden]"), ("비밀번호는 abcd", "비밀번호는 [hidden]"),
        ("Bearer eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.SflKxwRJSMeKKF2QT4", "Bearer [hidden]"),
        // Nothing secret in these.
        ("reset my password for the shop at 10:30", "reset my password for the shop at 10:30"), ("パスワードを忘れた", "パスワードを忘れた"), ("the secret santa party is tomorrow", "the secret santa party is tomorrow"),
    ])
    func secretsInOtherWords(text: String, kept: String) { #expect(Redaction.secrets(text) == kept) }

    /// It runs on the session's actor at every step, and a stop has to get through there.
    @Test func aPastedDocumentDoesNotHoldUpAStop() {
        for text in [String(repeating: "今天天气很好我们去公园吧，", count: 8000), String(repeating: "abcdefghij", count: 10_000), String(repeating: "“a@", count: 30_000)] {
            let start = ContinuousClock.now
            _ = Redaction.log(text)
            #expect(ContinuousClock.now - start < .milliseconds(300), "\(text.prefix(5))")
        }
    }

    // MARK: Faults planted by the review that no test noticed

    /// "Always allow" was given to a model that is harder to fool than the one that takes over.
    @Test func aWeakerModelThatTakesOverHasToAskAgain() async throws {
        let other = "openrouter:anthropic/claude-opus-5.6"
        let bench = Bench(items: [.init("TextField", "To", value: "ann@example.com"), .init("Button", "Send")]) { $0.strongerModel = other }
        await bench.desk.configure { $0.app = AppInfo(bundleID: "com.apple.mail", name: "Mail", windowTitle: "New Message") }
        await bench.desk.when(click: "Send") { $0.items[0].label = $0.items[0].label == "To" ? "To:" : "To" }
        _ = bench.model([Self.send, finish("Sent."), SessionLimitTests.stuck, SessionLimitTests.stuck])
        bench.shelf.models.withLock { $0[other] = ScriptedModel([Self.send, finish("Sent.")], profile: ModelProfile(id: "weak", trust: .strict)) }
        await bench.session.send(.submit("mail ann@example.com"))
        let question = try #require(await bench.until { $0.phase == .review }.question)
        await bench.session.send(.answer(question.id, .approved(.click, remember: true)))
        await bench.until { !$0.hasTask }
        await bench.session.send(.submit("mail ann@example.com again"))
        #expect(await bench.until { $0.phase == .review || !$0.hasTask }.question?.mayRemember == false)
        #expect(await bench.desk.performed.count { if case .click = $0 { true } else { false } } == 1)
        await bench.session.send(.stop)
    }

    @Test func aLimitSetAfterAnUnknownPriceIsNotGuessedAt() async {
        let bench = Bench([{ _ in [.usage(TokenUsage(dollars: nil)), .finished(summary: "ok")] }, finish("no")]) { $0.maxTaskDollars = nil; $0.maxSessionDollars = nil }
        #expect(await bench.run("x").ending == .completed("ok"))
        bench.shelf.choices.withLock { $0.maxSessionDollars = 5 }
        guard case .failed(let why) = await bench.run("y").phase else { Issue.record("it ran"); return }
        #expect(why.contains("price of an earlier task is unknown"))
    }

    @Test func whatWasOpenToOthersIsClosedAndNoLinkIsFollowed() throws {
        let folder = PrivateFolder(url: MemoryTests.folder()), files = FileManager.default
        try files.createDirectory(at: folder.url.appending(path: "log"), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755])
        #expect(files.createFile(atPath: folder.path("log/a"), contents: Data("old".utf8), attributes: [.posixPermissions: 0o644]))
        try folder.make()
        try folder.make("log")
        try folder.append(Data("new".utf8), to: "log/a")
        #expect(MemoryTests.permissions(folder.url.path) == 0o700 && MemoryTests.permissions(folder.path("log")) == 0o700 && MemoryTests.permissions(folder.path("log/a")) == 0o600)
        try files.createSymbolicLink(atPath: folder.path("log/b"), withDestinationPath: folder.path("log/a"))
        #expect(throws: PrivateFolder.Failure.self) { try folder.append(Data("x".utf8), to: "log/b") }
        #expect(folder.read("log/a") == Data("oldnew".utf8))
        try folder.remove("")
    }

    @Test func anInstantStepWithoutEffectIsForTheModel() async {
        let bench = Bench([finish("asked")], items: [.init("ScrollArea", "", frame: Rect(x: 0, y: 0, width: 800, height: 500))])
        await bench.desk.configure { $0.ignoresInput = true }
        _ = await bench.run("scroll to the bottom")
        #expect(bench.last.ending == .completed("asked"))
    }
}
