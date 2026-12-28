import XCTest
@testable import Wisp

/// A task that works behind another app needs the real mouse for a moment, while the companion is hidden.
@MainActor
final class HiddenWaitTests: HandsTestCase {
    func testWhoSeesNoCompanionHearsThatTheMouseWillMove() async throws {
        let app = try app(NotedHands())
        app.isActing = true
        app.waits(for: .hands)
        app.waits(for: nil)
        XCTAssertEqual(heard.all, [], "It stands beside the companion")
        app.isHidden = true
        app.waits(for: .window)
        XCTAssertEqual(heard.all, [], "Nothing happens to them")
        app.waits(for: .hands)
        app.waits(for: .hands)
        XCTAssertEqual(heard.all, ["I need your mouse and keyboard for a second."])
        app.isActing = false
        await app.shutdown()
    }
}
