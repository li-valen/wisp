import WispCore
import XCTest
@testable import WispCanvas
@testable import Wisp

/// Which hint a wish gets, and when it is a question for Claude after all.
@MainActor
final class TutorWishTests: TutorTestCase {
    private func ladder(_ text: String? = nil) async throws -> AppState {
        let app = try app()
        StubAPI.answer = pieces(text ?? Self.ladder, of: 9)
        try await ask(app, "How do I do exercise 7?")
        StubAPI.answer = ["Look at the second line."]
        return app
    }

    // MARK: The next problem

    func testLaterOnBeingStuckIsAboutSomethingNew() async throws {
        let app = try await ladder()
        later = .seconds(6 * 60)
        try await say(app, "Another hint")
        XCTAssertEqual(StubAPI.questions.count, 1, "This can only be about the last one")
        later += .seconds(4 * 60)
        try await say(app, "I'm stuck")
        XCTAssertEqual(StubAPI.questions.count, 1, "Four minutes after a hint it is about that hint")
        later += .seconds(6 * 60)
        try await ask(app, "I'm stuck")
        XCTAssertEqual(StubAPI.questions.count, 2)
        let last = try XCTUnwrap(request().texts.last)
        XCTAssertTrue(last.contains("They heard 3 parts of your last answer and have not seen the rest."), last)
        XCTAssertTrue(last.contains("Tutor mode is on"), last)
        await app.shutdown()
    }

    func testAnHourLaterNothingIsAboutTheOldHints() async throws {
        for sentence in ["Another hint", "Show me the answer", "I'm stuck"] {
            let app = try await ladder()
            let count = StubAPI.questions.count
            later += .seconds(3600)
            try await ask(app, sentence)
            XCTAssertEqual(StubAPI.questions.count, count + 1, sentence)
            // Whoever asks for the answer gets it, also with the mode on.
            XCTAssertEqual(try XCTUnwrap(request().texts.last).contains("Tutor mode is on"), sentence != "Show me the answer", sentence)
            await app.shutdown()
        }
    }

    func testInAnotherWindowBeingStuckIsAboutSomethingNew() async throws {
        let app = try await ladder()
        window = 8
        try await say(app, "Another hint")
        XCTAssertEqual(StubAPI.questions.count, 1, "A proof is written in another window than the exercise")
        try await say(app, "I'm stuck")
        XCTAssertEqual(StubAPI.questions.count, 1, "The last hint was asked for in this window")
        window = 9
        try await ask(app, "I'm stuck")
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    func testABoardThatWasClosedOpensAgainForWhoeverAsksForMore() async throws {
        let app = try await ladder()
        app.drawings.close(try XCTUnwrap(app.drawings.boards.first).id)
        try await say(app, "Show me")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.drawings.boards.map(\.board.math.lines.count), [4], "The line of the nudge is on it, too")
        await app.shutdown()
    }

    /// The nudge had no board, and the one that is closed belongs to the question before.
    func testClosingABoardFromBeforeDoesNotHideTheNextHint() async throws {
        let app = try app()
        StubAPI.answer = ["@board math \"Rank nullity\"\n@math \"\\dim V = 5\"\nIt adds up."]
        try await ask(app, "What is rank nullity?")
        StubAPI.answer = ["Where does it go?\n@hold\n" + Self.rungs[0] + "@hold\n" + Self.rungs[1]]
        try await ask(app, "How do I do exercise 7?")
        app.drawings.close(try XCTUnwrap(app.drawings.boards.first).id)
        try await say(app, "Another hint")
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["The kernel"])
        try await say(app, "Show me")
        XCTAssertEqual(app.drawings.boards.map(\.board.math.lines.count), [2])
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    func testWithItsBoardClosedBeingStuckIsAboutSomethingNew() async throws {
        let app = try await ladder()
        app.drawings.close(try XCTUnwrap(app.drawings.boards.first).id)
        try await ask(app, "I'm stuck")
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    // MARK: Too early

    /// Lines after the first sentence come one by one.
    private static let steps = [
        "@board math \"Steps\"\n@math \"a = b\"\nStart here.\n", "@math \"b = c\"\nThree steps.\n@math \"c = d\"\n@math \"d = e\"\n@math \"e = f\"\n",
        "@math \"f = g\"\nThat is all.\n",
    ].joined(separator: "@hold\n")

    private func lines(_ app: AppState) -> [String] { app.drawings.boards.first?.board.math.lines.map(\.latex) ?? [] }

    func testAskingTooEarlyLeavesNoHoleOnTheBoard() async throws {
        let app = try await ladder(Self.steps)
        app.ask("Another hint")
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertLessThan(lines(app).count, 5, "It is still being told")
        app.ask("Show me")
        try await quiet(app) { heard.all.last == "That is all." }
        XCTAssertEqual(lines(app), ["a = b", "b = c", "c = d", "d = e", "e = f", "f = g"])
        await app.shutdown()
    }

    func testStoppingLeavesNoHoleEither() async throws {
        let app = try await ladder(Self.steps)
        app.ask("Another hint")
        try await eventually("it speaks") { heard.all.last == "Three steps." }
        app.cancel()
        XCTAssertEqual(lines(app), ["a = b", "b = c", "c = d", "d = e", "e = f"])
        XCTAssertEqual(app.phase, .idle)
        XCTAssertFalse(app.speaker.isSpeaking)
        await app.shutdown()
    }

    func testARungThatWasNotTouchedIsNotSkipped() async throws {
        let app = try await ladder()
        app.ask("Another hint")
        app.ask("Another hint")
        try await quiet(app) { heard.all.count > 1 }
        XCTAssertEqual(heard.all, Self.words[0] + Self.words[1])
        XCTAssertEqual(app.tutor.rungsLeft, 2)
        await app.shutdown()
    }

    // MARK: No more hints

    func testJustTheAnswersMeansTheseToo() async throws {
        let app = try await ladder()
        let spoken = try await say(app, "Just give me the answers")
        XCTAssertEqual(spoken, ["Hints first is off."] + Self.words[1] + Self.words[2] + Self.words[3])
        XCTAssertFalse(app.isTutoring)
        XCTAssertNil(app.tutor.ladder)
        XCTAssertEqual(StubAPI.questions.count, 1)
        try await ask(app, "How do I do exercise 8?")
        let next = try request()
        XCTAssertFalse((next.texts + [next.system]).contains { $0.contains("nudge") || $0.contains("hint") }, "Nothing tells Claude to hold back")
        await app.shutdown()
    }

    /// Nothing is held back for this exercise, so only Claude has the answers.
    func testJustTheAnswersWithoutAHeldHintGoesToClaude() async throws {
        for isTutoring in [true, false] {
            heard.forget()
            let app = try app(isTutoring: isTutoring)
            StubAPI.answer = ["The kernel is zero."]
            let count = StubAPI.questions.count
            try await ask(app, "Just give me the answers")
            XCTAssertEqual(StubAPI.questions.count, count + 1)
            XCTAssertEqual(heard.all, (isTutoring ? ["Hints first is off."] : []) + ["The kernel is zero."])
            XCTAssertEqual(app.lastReply, "The kernel is zero.", "Claude must not learn to say the other")
            XCTAssertFalse(app.isTutoring)
            XCTAssertEqual(try request().texts.last, "Just give me the answers", "And no note about hints")
            await app.shutdown()
        }
    }

    // MARK: The solution

    /// It cannot be unheard, and whoever asks for a hint does not want it.
    func testAHintIsNeverTheSolution() async throws {
        let app = try await ladder()
        for part in [1, 2] {
            let spoken = try await say(app, "Another hint")
            XCTAssertEqual(spoken, Self.words[part])
        }
        for sentence in ["Another hint", "I'm stuck"] {
            let spoken = try await say(app, sentence)
            XCTAssertEqual(spoken.joined(separator: " "), "Only the solution is left. Say show me when you want it.")
            XCTAssertEqual(app.tutor.offer, .init(left: 1), "It is still there")
        }
        XCTAssertEqual(app.drawings.boards.map(\.board.math.lines.count), [3])
        let spoken = try await say(app, "Show me")
        XCTAssertEqual(spoken, Self.words[3])
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertFalse(app.conversation.exchanges.contains { $0.assistant.contains("Only the solution") })
        await app.shutdown()
    }

    /// Nobody knows that it is the last part until the answer is over.
    func testTheSolutionIsRecognizedWhileItStillArrives() async throws {
        let app = try app()
        try await askSlowly(app, pieces(Self.rungs[3], of: 6), pace: 0.03)
        app.ask("Another hint")
        try await quiet(app) { heard.all.count > 1 }
        XCTAssertEqual(heard.all.dropFirst().joined(separator: " "), "Only the solution is left. Say show me when you want it.")
        let spoken = try await say(app, "Show me")
        XCTAssertEqual(spoken, Self.words[3])
        await app.shutdown()
    }

    func testTheAnswerInOneWordOrAnother() async throws {
        for sentence in ["Just give me the answer", "Give me the solution"] {
            let app = try await ladder()
            let count = StubAPI.questions.count
            let spoken = try await say(app, sentence)
            XCTAssertEqual(spoken, Self.words[1] + Self.words[2] + Self.words[3], sentence)
            XCTAssertEqual(StubAPI.questions.count, count, sentence)
            XCTAssertTrue(app.isTutoring, "Only this time")
            await app.shutdown()
        }
    }

    // MARK: Nothing to see

    private static let onlyMarks = rungs[0] + "@hold\n@circle 10 20 30 40 \"Here\"\n"

    func testAHintThatOnlyMarksIsSkippedWithoutAWord() async throws {
        let app = try await ladder(Self.onlyMarks + "@hold\n" + Self.rungs[1] + "@hold\n" + Self.rungs[2])
        let spoken = try await say(app, "Another hint")
        XCTAssertEqual(spoken, Self.words[1])
        XCTAssertEqual(app.tutor.rungsLeft, 1)
        await app.shutdown()
    }

    func testWithoutAnotherOneClaudeIsAsked() async throws {
        for sentence in ["I give up", "Show me"] {
            let app = try await ladder(Self.onlyMarks)
            let count = StubAPI.questions.count
            let spoken = try await say(app, sentence)
            XCTAssertEqual(StubAPI.questions.count, count + 1)
            XCTAssertEqual(spoken, ["Look at the second line."], sentence)
            await app.shutdown()
        }
    }

    func testAHintThatOnlyDrawsStillSaysSo() async throws {
        let app = try await ladder(Self.rungs[0] + "@hold\n@math \"= 0\"\n")
        let spoken = try await say(app, "Show me")
        XCTAssertEqual(spoken, [Drawings.wordsForSilence])
        XCTAssertEqual(app.drawings.boards.first?.board.math.lines.count, 2)
        await app.shutdown()
    }

    // MARK: What is remembered

    /// Ten exchanges are remembered, and a hint is a part of one.
    func testHintsDoNotPushOutWhatWasSaidBefore() async throws {
        let app = try app()
        try await ask(app, "Remember that V is the space of polynomials")
        for number in 1 ... 3 {
            StubAPI.answer = pieces(Self.ladder, of: 40)
            try await ask(app, "Problem \(number)")
            for sentence in ["Another hint", "Another hint", "Show me"] { try await say(app, sentence) }
        }
        XCTAssertEqual(app.lastReply, Self.words[3].joined(separator: " "), "The panel shows the newest hint")
        try await ask(app, "Problem 4")
        let sent = try request().texts
        XCTAssertTrue(sent.contains("Remember that V is the space of polynomials"), "\(sent)")
        XCTAssertTrue(sent.contains("Problem 1") && sent.contains(Self.words.flatMap { $0 }.joined(separator: " ")), "\(sent)")
        await app.shutdown()
    }
}
