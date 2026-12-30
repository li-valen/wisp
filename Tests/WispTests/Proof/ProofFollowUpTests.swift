import WispCore
import XCTest
@testable import Wisp

/// How a check goes on, fails and ends, in whole questions.
@MainActor
final class ProofFollowUpTests: ProofTestCase {
    /// Asks a question that no answer comes to.
    private func fail(_ app: AppState, _ question: String) async throws {
        let answer = StubAPI.answer
        StubAPI.answer = []
        app.ask(question)
        try await eventually("it failed", within: 15) { if case .failed = app.phase { true } else { false } }
        StubAPI.answer = answer
    }

    func testTryAgainAfterACheckThatFailedIsTheSameCheck() async throws {
        let app = try app()
        try await fail(app, "Check my proof")
        let first = try sent().prompt
        try await ask(app, "Try again")
        XCTAssertEqual(try sent().prompt, first.replacing("Check my proof", with: "Try again"), "Nobody said that the proof was changed")
        try await fail(app, "Next gap")
        let next = try sent().prompt
        try await ask(app, "Try again")
        XCTAssertEqual(try sent().prompt, next.replacing("Next gap", with: "Try again"))
        await app.shutdown()
    }

    func testAskingWhyKeepsTheCheckOpen() async throws {
        let app = try app()
        try await ask(app, "Check my proof")
        try await ask(app, "Why is that a gap?")
        let why = try sent().prompt
        XCTAssertTrue(why.contains("Zero is left out.") && why.contains("why that step does not follow"), why)
        XCTAssertTrue(app.drawings.hasLastingMarks)
        try await ask(app, "I added the base case, but what's next?")
        XCTAssertTrue(try sent().prompt.contains("says they changed the proof"))
        XCTAssertEqual(notes.sharpPictures, 3)
        await app.shutdown()
    }

    /// The person looked something up in another app, which took the mark away.
    func testTheGapIsMarkedAgainWithoutStartingOver() async throws {
        let app = try app()
        for question in ["Check my proof", "Next gap"] { try await ask(app, question) }
        app.drawings.appActivated(200)
        XCTAssertFalse(app.drawings.hasLastingMarks)
        try await ask(app, "Where's the gap?")
        let prompt = try sent().prompt
        XCTAssertTrue(prompt.contains(ProofNote.namedHeading) && prompt.contains("look for no other gap"), prompt)
        XCTAssertFalse(prompt.contains("find the first step"), prompt)
        XCTAssertTrue(app.drawings.hasLastingMarks)
        try await ask(app, "Next gap")
        XCTAssertEqual(try sent().prompt.components(separatedBy: "\n- ").count, 3, "Both gaps are still known, and nothing else was named")
        await app.shutdown()
    }

    /// The selection reaches beyond what the picture shows, so it only goes along when a proof was mentioned.
    func testTheSelectionStaysHereUntilAProofIsMentioned() async throws {
        selection = { SelectedText("password = hunter2") }
        let app = try app()
        for question in ["What's the problem with this solution?", "Check my work", "Next gap", "Where did I go wrong?"] {
            try await ask(app, question)
            XCTAssertFalse(try sent().prompt.contains("hunter2"), question)
        }
        XCTAssertEqual([notes.sharpPictures, selectionReads], [4, 0])
        for question in ["Check my proof", "Next gap"] {
            try await ask(app, question)
            XCTAssertTrue(try sent().prompt.contains("hunter2"), question)
        }
        XCTAssertEqual(selectionReads, 2)
        await app.shutdown()
    }

    func testAVagueQuestionInAnotherAppIsAnOrdinaryOne() async throws {
        selection = { SelectedText("Dear Sam,") }
        let app = try app()
        for question in ["What's next?", "How do I fix it?"] {
            frontApp = 100
            try await ask(app, "Check my proof")
            frontApp = 200
            let reads = selectionReads
            try await ask(app, question)
            XCTAssertEqual(try sent().prompt, app.prompt(for: question, board: nil), "Nothing of the proof")
            XCTAssertEqual(selectionReads, reads)
            XCTAssertFalse(app.drawings.hasLastingMarks)
        }
        await app.shutdown()
    }

    func testWhatToDoHereIsNeverAboutTheGap() async throws {
        let app = try app()
        for question in ["What should I do here?", "What do I do now?"] {
            try await ask(app, "Check my proof")
            try await ask(app, question)
            // It may be about a game, too, so what Claude hears of those can stand before it.
            XCTAssertTrue(try sent().prompt.hasSuffix(app.prompt(for: question, board: nil)), "Nothing of the proof")
            XCTAssertFalse(try sent().prompt.contains("Check my proof"))
        }
        await app.shutdown()
    }
}
