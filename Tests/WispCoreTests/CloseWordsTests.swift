import XCTest
@testable import WispCore

final class CloseWordsTests: XCTestCase {
    func testBoardsAreClosedByName() {
        for words in ["Close the board.", "Okay, close that board please", "Clear the board", "Can you close this board?", "put away the board"] {
            XCTAssertEqual(CloseWords.wish(in: words), .board, words)
        }
        for words in ["Close the boards", "Close all boards.", "close all my boards now"] { XCTAssertEqual(CloseWords.wish(in: words), .all, words) }
    }

    func testEverythingElseIsForClaude() {
        for words in ["Close it", "Close that", "Close the window", "Close the board meeting", "Delete the board", "How do I close the board?", "Don't close the board", ""] {
            XCTAssertNil(CloseWords.wish(in: words), words)
        }
    }

    /// Or half of it would go to Claude early.
    func testEveryBeginningMayBecomeOne() {
        for words in ["Close all my boards", "please get rid of the board"] {
            for end in words.indices { XCTAssertTrue(CloseWords.mayBecomeWish(String(words[..<end])), String(words[..<end])) }
        }
        for words in ["Close it", "Clear the list", "Open the board"] { XCTAssertFalse(CloseWords.mayBecomeWish(words), words) }
    }
}
