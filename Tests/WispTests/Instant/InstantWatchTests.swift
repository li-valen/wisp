import LiveWatchCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Owner's rule 5: no command turns the live view on, or macOS would show its sign for a scroll.
@MainActor
final class InstantWatchTests: WatchTestCase {
    func testACommandNeverStartsTheLiveView() async throws {
        let hands = NotedHands()
        let app = try app(hands)
        for (count, sentence) in ["scroll down", "press command t", "stop", "next tab"].enumerated() {
            app.ask(sentence)
            try await eventually(sentence) { hands.performed.count >= [1, 2, 2, 3][count] && app.phase == .idle }
        }
        XCTAssertEqual(feed.timesWanted, 0)
        XCTAssertEqual(picturesTaken, 0)
        XCTAssertEqual(hands.reads, 0, "and nobody read a list of controls")
        await app.shutdown()
    }
}
