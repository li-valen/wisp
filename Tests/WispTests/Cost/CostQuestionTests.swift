import WispCore
import XCTest
@testable import Wisp

/// What an answer took, from the stream to the line under it.
@MainActor
final class CostQuestionTests: CostTestCase {
    private func line(_ app: AppState) -> String? { app.record.cost?.words(in: Locale(identifier: "en_US")) }

    func testAnAnswerIsCounted() async throws {
        let app = try app(CountedAPI.session(.init()))
        XCTAssertNil(line(app))
        try await ask(app)
        XCTAssertEqual(line(app), "1 look, 6,200 tokens")
        XCTAssertEqual(app.record.cost?.tokens, TokenCount(fresh: 1_000, kept: 5_000, written: 200, isWhole: true))
        try await ask(app, "And Open?")
        XCTAssertEqual(line(app), "1 look, 6,200 tokens", "only the last answer")
        await app.shutdown()
    }

    func testEveryLookOfATaskIsCounted() async throws {
        let click = CostTestCase.steps("Sure.\n@do click e1\n"), done = CostTestCase.steps("@do done \"Sent it.\"\n")
        let hands = NotedHands()
        let app = try app(CountedAPI.session(.init(text: click), .init(text: click), .init(text: done, fresh: 3_300)), hands: hands)
        try await ask(app, "Click Send twice")
        XCTAssertEqual(hands.performed.count, 2)
        XCTAssertEqual(CountedAPI.questions.count, 3)
        XCTAssertEqual(app.record.cost?.looks.count, 3)
        // "done" ends the last reply, mostly before Claude says how much it wrote.
        XCTAssertEqual(line(app), "3 looks, 21,000 tokens")
        XCTAssertEqual(app.record.end, "done")
        await app.shutdown()
    }

    /// The panel still shows the answer before, so its cost stays, too.
    func testAQuestionThatFailsLeavesTheLineAlone() async throws {
        let app = try app(CountedAPI.session(.init(), .init(status: 400)))
        try await ask(app)
        _ = try await fail(app, "And Open?")
        XCTAssertEqual(app.lastReply, "From the API.")
        XCTAssertEqual(line(app), "1 look, 6,200 tokens")
        await app.shutdown()
    }

    func testAnAnswerThatWasStoppedShowsWhatWasRead() async throws {
        let app = try app(CountedAPI.session(.init(text: "First this. Then something long that never ends", stays: true)))
        app.ask("Where is Save?")
        try await eventually("it began to talk") { app.phase == .speaking }
        app.cancel()
        XCTAssertEqual(line(app), "1 look, 6,000 tokens")
        XCTAssertEqual(app.record.cost?.tokens.isWhole, false)
        await app.shutdown()
    }

    /// Claude Code names the counts in the same events, one level deeper.
    func testThePlanIsCounted() async throws {
        let client = PlanClient(setup: try setup())
        let question = ScreenQuestion(prompt: "counted", images: [], history: [], model: .opus, system: "S")
        let outcome = await read(try await client.ask(question))
        XCTAssertEqual(outcome.text, "Counted.")
        XCTAssertEqual(question.meter.count, TokenCount(fresh: 12, stored: 900, kept: 5_000, written: 40, isWhole: true))
        await client.shutdown()
    }

    func testWhatItCostsIsNoPartOfTheQuestion() {
        let one = ScreenQuestion(prompt: "p", images: [], history: [], model: .opus)
        let other = ScreenQuestion(prompt: "p", images: [], history: [], model: .opus)
        for line in ["message_start", "message_delta"] {
            let usage = #"{"input_tokens":5}"#
            if let news = ClaudeStreamParser.read(line: #"data: {"type":"\#(line)","message":{"usage":\#(usage)},"usage":\#(usage)}"#).tokens { one.meter.hear(news) }
        }
        XCTAssertEqual(one.meter.count.total, 5)
        XCTAssertEqual(one, other)
    }

    /// With "Hints first" the rest still arrives after the first hint was told, and the line under it was drawn.
    func testTheLineIsDrawnAgainWhenTheRestIsHere() async throws {
        let record = AnswerRecord()
        let question = ScreenQuestion(prompt: "p", images: [], history: [], model: .opus)
        record.asked(question)
        question.meter.hear(try XCTUnwrap(ClaudeStreamParser.read(line: #"data: {"type":"message_start","message":{"usage":{"input_tokens":5000}}}"#).tokens))
        record.settle()
        var changes = 0
        let watching = record.objectWillChange.sink { changes += 1 }
        question.meter.hear(try XCTUnwrap(ClaudeStreamParser.read(line: #"data: {"type":"message_delta","usage":{"output_tokens":900}}"#).tokens))
        try await eventually("it is drawn again") { changes == 1 }
        XCTAssertEqual(record.cost?.tokens.total, 5_900)
        watching.cancel()
    }

    func testWhoeverWaitsForTheEndIsToldOnce() throws {
        func news(_ line: String) throws -> TokenNews { try XCTUnwrap(ClaudeStreamParser.read(line: "data: " + line).tokens) }
        let (early, meter) = (TokenMeter(), TokenMeter())
        nonisolated(unsafe) var calls = 0
        meter.reads(from: early)
        meter.whenWhole { calls += 1 }
        early.hear(try news(#"{"type":"message_start","message":{"usage":{"input_tokens":5}}}"#))
        XCTAssertEqual(calls, 0)
        early.hear(try news(#"{"type":"message_delta","usage":{"output_tokens":7}}"#))
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(meter.count, TokenCount(fresh: 5, written: 7, isWhole: true))
    }
}

/// With a head start, the answer that counts is one to a question that was asked before.
@MainActor
final class EarlyCostTests: EarlyTestCase {
    func testAnEarlyAnswerIsCountedAndSaidToBeEarly() async throws {
        let app = try app(session: CountedAPI.session(.init(written: 300)))
        try await hold(app)
        XCTAssertEqual(CountedAPI.questions.count, 1)
        XCTAssertEqual(app.record.cost?.tokens, TokenCount(fresh: 1_000, kept: 5_000, written: 300, isWhole: true))
        XCTAssertTrue(app.record.looks.first?.meter.isEarly == true)
        XCTAssertTrue(app.report().text.contains("asked while they were down"))
        await app.shutdown()
    }

    /// The panel says under "Head start" what those cost.
    func testAnEarlyQuestionInVainIsNotAPartOfTheAnswer() async throws {
        let app = try app(session: CountedAPI.session(.init(fresh: 90_000), .init()))
        ears.script.timedWords = [.init("where do I find the", 0 ... 300), .init("chart button today", 1_300 ... 1_600)]
        try await hold(app, for: 1_650)
        XCTAssertGreaterThan(CountedAPI.questions.count, 1)
        XCTAssertEqual(app.record.cost?.tokens.total, 6_200)
        await app.shutdown()
    }
}
