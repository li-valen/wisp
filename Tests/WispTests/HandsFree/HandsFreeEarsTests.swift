import WispCore
import XCTest
@testable import Wisp

/// What may listen to a whole room, and what the panel says about it.
@MainActor
final class HandsFreeEarsTests: EarsTestCase {
    func testASoundThatWouldGoToAppleIsNotListenedTo() async throws {
        choosy.ways[""] = .throughApple(Locale(identifier: "da-DK"))
        let app = try listeningApp()
        app.startHandsFree()
        XCTAssertFalse(app.isHandsFree)
        XCTAssertFalse(app.dictation.isListening)
        XCTAssertEqual(app.phase, .failed(AppState.wordsForThisMacOnly))
        app.beginListening()
        XCTAssertEqual(app.phase, .listening, "A hold is as ever")
        await app.shutdown()
    }

    /// Each time, and without the panel: also with the ember hidden.
    func testTheSlipIsThereFromTheFirstMomentToTheEnd() async throws {
        let app = try listeningApp()
        for isHidden in [false, true] {
            app.isHidden = isHidden
            XCTAssertNil(app.handsFree.board.news)
            app.startHandsFree()
            XCTAssertNotNil(app.handsFree.board.news)
            XCTAssertNil(app.notice, "The slip says it")
            app.handsFree.board.onEnd()
            XCTAssertFalse(app.isHandsFree, "Its cross ends it")
            XCTAssertNil(app.handsFree.board.news)
        }
        app.startHandsFree()
        await app.shutdown()
        XCTAssertFalse(app.isHandsFree)
        XCTAssertFalse(app.dictation.isListening)
        XCTAssertNil(app.handsFree.board.news)
    }
}
