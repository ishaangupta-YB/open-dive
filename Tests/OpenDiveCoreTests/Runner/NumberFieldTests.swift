import OpenDiveCore
import OpenDiveTestKit
import Testing

/// The month of a date that was given "02" says "2". "No effect seen" then made a model set it again and again (found by SkyBench).
@Suite(.timeLimit(.minutes(1))) struct NumberFieldTests {
    static func outcome(_ role: String, shows: String, given: String) async -> StepOutcome? {
        let desk = FakeDesktop(items: [.init(role, "Month", value: shows)])
        await desk.configure { $0.ignoresInput = true } // what it shows is what the test says
        let model = ScriptedModel([{ h in
            guard case .element(let id) = h.find("Month") else { return [] }
            return [.action(.setValue(id, given))]
        }, { _ in [.finished(summary: "The month did not change.")] }])
        let runner = TaskRunnerTests.runner(desk, model)
        _ = await runner.run("February")
        return await runner.transcript.lazy.compactMap { if case .result(_, let outcome) = $0 { outcome } else { nil } }.first
    }

    @Test func aNumberIsTheSameHoweverItIsWritten() async {
        #expect(await Self.outcome("Incrementor", shows: "2", given: "02") == .verified)
        #expect(await Self.outcome("Slider", shows: "40", given: "40.0") == .verified)
        #expect(await Self.outcome("Incrementor", shows: "2", given: "3") == .unverified)
    }

    /// A postcode or a telephone number loses its meaning with its zero.
    @Test func inATextFieldEveryDigitCounts() async {
        #expect(await Self.outcome("TextField", shows: "2", given: "02") == .unverified)
    }
}
