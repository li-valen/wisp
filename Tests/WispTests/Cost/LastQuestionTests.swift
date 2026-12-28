import WispCore
import XCTest
@testable import Wisp

/// "Last question" in a report is one question, from letting go of the keys to its last look, and never parts of two.
@MainActor
final class LastQuestionTests: CostTestCase {
    private func lastQuestion(_ app: AppState) throws -> Substring {
        let text = app.report().text
        return text[try XCTUnwrap(text.range(of: "Last question"), text).lowerBound...]
    }

    /// Nothing of an answer that came before, and nothing that was earlier than the question itself.
    private func assertNothingFromBefore(_ app: AppState, line: UInt = #line) throws {
        let text = try lastQuestion(app)
        XCTAssertFalse(text.contains("Answered by"), String(text), line: line)
        XCTAssertFalse(text.contains("Look 1"), String(text), line: line)
        XCTAssertTrue(text.contains("Claude was not asked."), String(text), line: line)
        assertNoNegativeTime(text, line: line)
    }

    private func assertNoNegativeTime(_ text: Substring, line: UInt = #line) {
        XCTAssertNil(text.firstMatch(of: #/ -\d/#), String(text), line: line)
    }

    private func tapTwice(_ app: AppState) async throws {
        for _ in 0 ..< 2 {
            try await hold(app, for: 60)
            try await Task.sleep(for: .milliseconds(80))
        }
    }

    // MARK: A tap is no question

    /// Two taps open the panel, and the panel has the button.
    func testTwoTapsLeaveTheLastQuestionAsItWas() async throws {
        let app = try app(CountedAPI.session(.init()))
        try await hold(app)
        try await finish(app)
        let before = try lastQuestion(app)
        XCTAssertTrue(before.contains("First sound"), String(before))
        try await tapTwice(app)
        XCTAssertEqual(try lastQuestion(app), before)
        await app.shutdown()
    }

    func testATapDuringAnAnswerLeavesItsStepsAlone() async throws {
        let app = try app(CountedAPI.session(.init(text: "First this. Then something long that never ends", stays: true)))
        app.ask("Where is Save?")
        try await eventually("it began to talk") { app.phase == .speaking }
        try await hold(app, for: 60)
        app.cancel()
        let text = try lastQuestion(app)
        XCTAssertTrue(text.contains("Claude's first word"), String(text))
        XCTAssertTrue(text.contains("Answered by claude-sonnet-5-6"), String(text))
        assertNoNegativeTime(text)
        await app.shutdown()
    }

    func testTapsAloneAreNoQuestion() async throws {
        let app = try app(CountedAPI.session(.init()))
        try await tapTwice(app)
        XCTAssertTrue(app.report().text.contains("Nothing was asked since Wisp was opened."))
        await app.shutdown()
    }

    // MARK: A question that never gets to Claude

    func testNothingHeardAfterAnAnswer() async throws {
        let app = try app(CountedAPI.session(.init()), hearing: SpokenScript(finalText: "", timedWords: []))
        try await ask(app)
        let cost = app.record.cost?.tokens
        try await hold(app)
        try await eventually("it failed", within: 10) { if case .failed = app.phase { true } else { false } }
        try assertNothingFromBefore(app)
        XCTAssertTrue(try lastQuestion(app).contains("Last problem: no words were heard"))
        XCTAssertEqual(app.record.cost?.tokens, cost, "the panel still shows the answer before")
        await app.shutdown()
    }

    func testAnOwnAnswerAfterAnAnswer() async throws {
        let app = try app(CountedAPI.session(.init()), hearing: SpokenScript(timedWords: [.init("tutor mode on", 0 ... 400)]))
        try await ask(app)
        try await hold(app)
        try await eventually("Wisp said it", within: 10) { heard.all.count == 2 && app.phase == .idle }
        XCTAssertEqual(CountedAPI.questions.count, 1)
        try assertNothingFromBefore(app)
        XCTAssertTrue(try lastQuestion(app).contains("letting go of the keys"))
        await app.shutdown()
    }

    func testAnOwnAnswerToATypedSentence() async throws {
        let app = try app(CountedAPI.session(.init()))
        try await hold(app)
        try await finish(app)
        try await ask(app, "Tutor mode on")
        XCTAssertEqual(CountedAPI.questions.count, 1)
        try assertNothingFromBefore(app)
        XCTAssertFalse(try lastQuestion(app).contains("letting go of the keys"))
        await app.shutdown()
    }

    /// It is settled before the next question empties everything.
    func testAnInterruptedAnswerKeepsItsCostInThePanel() async throws {
        let app = try app(CountedAPI.session(.init(text: "First this. Then something long that never ends", stays: true)))
        app.ask("Where is Save?")
        try await eventually("it began to talk") { app.phase == .speaking }
        app.ask("Tutor mode on")
        XCTAssertEqual(app.lastReply, "First this.")
        XCTAssertEqual(app.record.cost?.tokens.read, 6_000)
        try await finish(app)
        try assertNothingFromBefore(app)
        await app.shutdown()
    }

    func testAQuestionWithoutTheSetup() async throws {
        let app = try app(CountedAPI.session(.init()))
        try await ask(app)
        app.removeKey()
        _ = try await fail(app, "And Open?")
        try assertNothingFromBefore(app)
        XCTAssertTrue(try lastQuestion(app).contains("Return or a click: no steps.\n"))
        XCTAssertTrue(try lastQuestion(app).contains("Last problem: the setup was not finished"))
        await app.shutdown()
    }

    // MARK: The buttons for hints

    /// The connection was lost before all of the hints were here, so the button asks Claude again.
    func testAButtonThatAsksClaudeIsAQuestionOfItsOwn() async throws {
        try settings().set(true, forKey: "hintsFirst")
        let begun = TutorTestCase.rungs[0] + "@hold\n" + TutorTestCase.rungs[1] + "@hold\nEach half"
        let app = try app(CountedAPI.session(.init(text: begun, breaksWith: "api_error"), .init(text: "Each half lands on zero.")))
        try await ask(app, "How do I do exercise 7?")
        try await Task.sleep(for: .milliseconds(1_200))
        app.pressedForMore(all: true)
        try await eventually("Claude was asked again", within: 15) { CountedAPI.questions.count == 2 && app.phase == .idle }
        let (start, look) = (try XCTUnwrap(app.record.times?.start), try XCTUnwrap(app.record.looks.first))
        XCTAssertEqual(app.record.looks.count, 1)
        XCTAssertLessThan(start.duration(to: look.askedAt), .seconds(1), "counted from the click")
        assertNoNegativeTime(try lastQuestion(app))
        await app.shutdown()
    }

    func testAButtonThatTellsWhatIsHereAlready() async throws {
        try settings().set(true, forKey: "hintsFirst")
        let app = try app(CountedAPI.session(.init(text: TutorTestCase.ladder)))
        try await ask(app, "How do I do exercise 7?")
        app.pressedForMore(all: false)
        try await eventually("the hint was told", within: 15) { heard.all.count == 2 && app.phase == .idle }
        XCTAssertEqual(CountedAPI.questions.count, 1)
        try assertNothingFromBefore(app)
        await app.shutdown()
    }
}
