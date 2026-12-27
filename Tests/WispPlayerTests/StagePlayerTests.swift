import WispVisuals
import XCTest
@testable import WispPlayer

@MainActor
final class StagePlayerTests: XCTestCase {
    func testStartsWithTheStillPicture() {
        XCTAssertEqual(StagePlayer(Reel(Stage(kind: .plot))).playback.phase, .still)
    }
}
