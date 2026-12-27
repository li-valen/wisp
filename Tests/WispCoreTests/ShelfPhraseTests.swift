import WispCore
import XCTest

/// Which sentences are for the shelf. Everything else has to reach Claude.
final class ShelfPhraseTests: XCTestCase {
    func testAskingForAllBoards() {
        for text in [
            "Show my boards", "show my boards.", "Show me all my boards", "Wisp, show me my boards please", "Can you open my boards?",
            "Open the board shelf", "Where are my boards?", "show the boards",
        ] { XCTAssertEqual(ShelfPhrase(text), .showAll, text) }
    }

    func testAskingForOneBoard() {
        let phrases = [
            "Bring back the rank nullity board": "rank nullity", "bring back rank nullity": "rank nullity",
            "Bring the rank-nullity board back, please.": "rank nullity", "Could you reopen the snake lemma diagram?": "snake lemma",
            "Hey Wisp, bring back my board about eigenvalues": "eigenvalues", "Bring back that chart of sales in March": "sales in march",
            "Open the login flow board again": "login flow", "Show me the login flow board again": "login flow",
        ]
        for (text, subject) in phrases { XCTAssertEqual(ShelfPhrase(text), .bringBack(subject), text) }
    }

    func testAskingForTheLastOne() {
        for text in ["Bring back the last board", "bring that board back", "Bring back the board", "Bring back my last diagram", "reopen the board"] {
            XCTAssertEqual(ShelfPhrase(text), .bringBackLast, text)
        }
    }

    func testOtherQuestionsAreNotForTheShelf() {
        for text in [
            "", "Show my boards on Pinterest", "How do I bring back the Dock?", "Show me the login flow", "Draw a board about rank and nullity",
            "Open the settings", "Bring back", "Bring it back", "Add a step to the board", "Show me how boards work", "What is on my boards today?",
            "Bring back the rank nullity board and add a line about the image", "Why did they bring back the old board?",
            "Show me the board again but simpler",
        ] { XCTAssertNil(ShelfPhrase(text), text) }
    }
}
