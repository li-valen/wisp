import HeadStartCore
import WispCore
import XCTest
@testable import Wisp

/// The head start without a key: the same early question as in a hold, and at most two of them.
@MainActor
final class HandsFreeEarlyTests: EarlyTestCase {
    private func listening(_ parts: [(words: String, at: Int)], keeping: Duration = .zero) throws -> AppState {
        let app = try app("")
        ears.turns = [HandsFreeTestCase.says(parts)]
        app.handsFree.timing.secondThought = keeping
        app.startHandsFree()
        return app
    }

    func testAnEarlyQuestionIsTheOneThatIsAnswered() async throws {
        let app = try listening([("where is the chart button", 100)])
        answer("In the toolbar.")
        try await eventually("Claude is asked before the sentence counts as over") { StubAPI.questions.count == 1 && app.isHeld }
        XCTAssertTrue(app.headStart.isAsked)
        XCTAssertEqual(heard.all, [])
        try await eventually("it was answered", within: 6) { app.lastReply == "In the toolbar." && app.phase == .idle }
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.headStart.record.right, 1)
        app.endHandsFree()
        await app.shutdown()
    }

    func testAPauseAsksEarlyTwiceAtMostAndTheWholeSentenceCounts() async throws {
        let app = try listening([("where is the chart button", 100), ("in the second window", 1_900), ("of my old Mac", 3_600), ("in the hall", 5_200)])
        try await eventually("it was answered", within: 12) { !app.lastReply.isEmpty && app.phase == .idle }
        XCTAssertEqual(app.lastQuestion, "where is the chart button in the second window of my old Mac in the hall")
        XCTAssertLessThanOrEqual(StubAPI.questions.count, 3, "Two in vain, and the one that counts")
        app.endHandsFree()
        await app.shutdown()
    }
}
