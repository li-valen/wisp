import LiveWatchCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Reading a page and the live view of a task: a question never starts it, and a task keeps it.
@MainActor
final class WatchedPageTests: WatchTestCase {
    private static let help = "You have 30 days."

    /// macOS shows its sharing sign for a task, and never because Wisp reads.
    func testReadingNeverStartsIt() async throws {
        let app = try app(NotedHands(), pages: NotedPages(Self.help))
        answer("Moment.\n@do read page\n", "30 days.", "30 days, as I said.")
        for question in ["How long can I return it?", "Summarize this page"] {
            app.ask(question)
            try await finish(app)
        }
        XCTAssertEqual(StubAPI.questions.count, 3)
        XCTAssertEqual(feed.timesWanted, 0)
        XCTAssertEqual(picturesTaken, 2, "one for each question, and none for the page")
        await app.shutdown()
    }

    /// The turn after it has the pictures of the one before, which the live view took. A pixel still means the same place in them.
    func testInTheMiddleOfATaskItGoesOn() async throws {
        let hands = NotedHands(commandTime: .milliseconds(150)), aims = NotedAims(hands), noted = NotedPages(Self.help)
        let app = try app(hands, listing: aims, pages: noted)
        answer("Sure.\n@do key cmd+n\n@do wait 1\n", "@do read page\n", "@do click 100 50 safe\n@do done \"There.\"\n")
        app.ask("Make a new message for each lamp on this page")
        try await finish(app)
        XCTAssertEqual(noted.asked, [.text])
        XCTAssertEqual(hands.performed.count, 2)
        XCTAssertEqual(Set(aims.clicks.map { "\($0.x) \($0.y)" }), ["100.0 50.0"])
        XCTAssertEqual(feed.timesWanted, 1)
        let taken = try whoTookThem()
        XCTAssertEqual(taken.count, 3)
        XCTAssertEqual(taken[2], taken[1], "the same picture")
        try await assertOff("the task")
        await app.shutdown()
    }
}
