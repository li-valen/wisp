import WispCore
import XCTest
@testable import Wisp

/// What somebody hears when the keys go down and up again, and what the recognizer is told then.
@MainActor
final class TalkBeginsTests: HandsTestCase {
    func testBothSoundsArePlayedForTheKeysAndForAClick() async throws {
        for way in [Press.Way.keys, .click] {
            let cues = NotedCues()
            answer("It is up here.")
            let app = try app(NotedHands(), hearing: EarlyTestCase.script("Where is it?"), cues: cues)
            app.beginListening(by: way)
            XCTAssertEqual(cues.played, [.listen], "at once")
            try await Task.sleep(for: .milliseconds(600))
            app.finishListening()
            XCTAssertEqual(cues.played, [.listen, .heard])
            try await finish(app)
            XCTAssertEqual(cues.played, [.listen, .heard])
            await app.shutdown()
        }
    }

    /// Two taps open the panel, and nothing was said.
    func testATapHasOnlyTheFirst() async throws {
        let cues = NotedCues()
        let app = try app(NotedHands(), cues: cues)
        app.beginListening()
        app.finishListening()
        XCTAssertEqual(cues.played, [.listen])
        await app.shutdown()
    }
}
