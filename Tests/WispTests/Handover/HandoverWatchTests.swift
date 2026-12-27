import WispCore
import XCTest
@testable import Wisp

/// "Do it for me" on a Mac whose screens could be watched, and that can be locked.
@MainActor
final class HandoverWatchTests: WatchTestCase {
    private static let shown = "@point 60 40 \"Share\"\nUp here."

    private func explained(_ hands: NotedHands) async throws -> AppState {
        let app = try app(hands)
        app.drawings.handover.place = { WorkPlace(app: "Mail", process: 100, window: 7) }
        app.drawings.handover.still = { .seconds(9) }
        app.ask("How do I export this?")
        try await finish(app)
        XCTAssertNotNil(app.drawings.handover.slip)
        return app
    }

    /// macOS shows its sign while something is watched, and offering to do something is not doing it.
    func testNothingIsWatchedBeforeTheFirstStep() async throws {
        answer(Self.shown, "Sure.\n@do key cmd+n\n", "@do done \"It is there.\"")
        let hands = NotedHands(commandTime: .milliseconds(100))
        let app = try await explained(hands)
        XCTAssertEqual(feed.timesWanted, 0)
        app.onAct = { [feed] in XCTAssertEqual(feed.timesWanted, 0, "Not before the first step") }
        app.drawings.handover.accept()
        try await finish(app)
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(feed.timesWanted, 1)
        try await assertOff("the task")
        XCTAssertEqual(try whoTookThem().prefix(2), [["camera"], ["camera"]], "The pictures of both questions are single ones")
        await app.shutdown()
    }

    /// Whoever unlocks the Mac may be somebody else.
    func testALockForgetsWhatWasShown() async throws {
        answer(Self.shown)
        let app = try await explained(NotedHands())
        app.gate.onLock?()
        XCTAssertNil(app.drawings.handover.slip)
        XCTAssertNil(app.drawings.handover.takes("Do it for me"))
        await app.shutdown()
    }
}
