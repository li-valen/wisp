import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Reading and the head start: the page is there before the keys are up, the early answer counts, and one that reads waits like any other.
@MainActor
final class EarlyPageTests: EarlyTestCase {
    func testThePageGoesAlongEarlyAndIsReadOnce() async throws {
        let noted = NotedPages("You have 30 days.", "Another page by now.")
        pages = noted
        let app = try app("summarize this page for me")
        answer("You have 30 days.")
        try await hold(app) { XCTAssertEqual(StubAPI.questions.count, 1, "asked early") }
        XCTAssertEqual(StubAPI.questions.count, 1, "and the early one counted")
        XCTAssertEqual(noted.asked, [.text])
        XCTAssertTrue(try sent(0).prompt.contains("You have 30 days."))
        await app.shutdown()
    }

    /// Nothing is read before the person has let go, because nobody may know yet what Claude has written.
    func testAnEarlyAnswerThatWantsToReadWaitsForTheRelease() async throws {
        let noted = NotedPages("You have 30 days.")
        pages = noted
        let app = try app("how long can I return it")
        answer("Moment.\n@do read page\n", "You have 30 days.")
        try await hold(app) {
            XCTAssertEqual(StubAPI.questions.count, 1)
            XCTAssertEqual(noted.asked, [])
            XCTAssertEqual(heard.all, [])
        }
        XCTAssertEqual(noted.asked, [.text])
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(heard.all.last, "You have 30 days.")
        await app.shutdown()
    }

    func testAnOrdinaryEarlyQuestionReadsNothing() async throws {
        let noted = NotedPages("You have 30 days.")
        pages = noted
        let app = try app()
        answer("Up there.")
        try await hold(app)
        XCTAssertEqual(noted.asked, [])
        await app.shutdown()
    }
}
