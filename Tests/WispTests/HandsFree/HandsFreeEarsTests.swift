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

    func testTheHintComesThreeTimes() async throws {
        let app = try listeningApp()
        for count in 1 ... 5 {
            app.startHandsFree()
            XCTAssertEqual(app.notice == app.wordsForListening, count <= 3, "\(count)")
            app.endHandsFree()
        }
        app.isHidden = true
        app.startHandsFree()
        XCTAssertEqual(app.notice, app.wordsForListening, "Without the ember no ring says it")
        await app.shutdown()
        XCTAssertFalse(app.isHandsFree)
        XCTAssertFalse(app.dictation.isListening)
    }
}
