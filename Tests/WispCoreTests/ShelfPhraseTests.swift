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
            "Bring back the rank nullity board": "rank nullity", "Bring the rank-nullity board back, please.": "rank nullity",
            "Could you reopen the snake lemma diagram?": "snake lemma",
            "Hey Wisp, bring back my board about eigenvalues": "eigenvalues", "Bring back that chart of sales in March": "sales in march",
        ]
        for (text, subject) in phrases { XCTAssertEqual(ShelfPhrase(text), .bringBack(subject), text) }
    }

    /// Nothing says that it is a board, so whole words of it have to be on one.
    func testBringingBackSomethingThatIsNotCalledABoard() {
        let phrases = [
            "bring back rank nullity": "rank nullity", "Reopen the tab": "tab", "Bring back the app": "app", "Get back the eigenvalues, please": "eigenvalues",
        ]
        for (text, subject) in phrases { XCTAssertEqual(ShelfPhrase(text), .bringBackAnything(subject), text) }
    }

    /// Said right after a board was closed by accident. "It" is no word to look for.
    func testReopeningItMeansWhatWasClosed() {
        for text in ["Reopen it", "reopen it, please", "Reopen that", "Reopen that one", "Can you reopen this one?", "Bring back that one"] {
            XCTAssertEqual(ShelfPhrase(text), .bringBackClosed, text)
        }
    }

    /// These can be about something on the screen as well, so a board needs the title.
    func testAskingForOneWithWordsThatAreSaidAboutOtherThings() {
        let phrases = [
            "Open the login flow board again": "login flow", "Show me the login flow board again": "login flow", "Show me the chart of sales again": "sales",
            "Show me the rank nullity board": "rank nullity", "Show my board about eigenvalues": "eigenvalues", "Open the project timeline": "project",
            "Can you open my snake lemma diagram, please?": "snake lemma",
        ]
        for (text, subject) in phrases { XCTAssertEqual(ShelfPhrase(text), .open(subject), text) }
    }

    func testAskingForTheLastOne() {
        for text in [
            "Bring back the last board", "bring that board back", "Bring back the board", "Bring back my last diagram", "reopen the board", "Bring back the graph",
            "Open the last board", "Show me my last board", "Show me the last diagram again",
        ] { XCTAssertEqual(ShelfPhrase(text), .bringBackLast(kind: nil), text) }
    }

    func testAskingForTheLastOneOfAKind() {
        let phrases = [
            "Bring back the chart": "chart", "Bring back the last timeline": "timeline", "Bring the tree back": "tree", "Bring back the flow chart": "flow",
            "Bring back the flowchart": "flow", "Reopen the tree diagram": "tree", "Bring back the math board": "math", "Show me the last chart again": "chart",
        ]
        for (text, kind) in phrases { XCTAssertEqual(ShelfPhrase(text), .bringBackLast(kind: kind), text) }
    }

    func testMyBoardIsMyBoardsWithoutItsLastLetter() {
        for text in ["Show my board", "Show me my board", "Open my board, please", "Where is my board?"] { XCTAssertEqual(ShelfPhrase(text), .showAll, text) }
        for text in ["Show the board", "Show me a board", "Open this board", "Open the board"] { XCTAssertNil(ShelfPhrase(text), text) }
    }

    func testAskingForANewOneIsForClaude() {
        for text in [
            "Open a new board", "Open a board", "Open a blank board", "Open another board", "Open the new timeline", "Open a board about kernels",
            "Show me a board about kernels again", "Show me a rank nullity board",
        ] { XCTAssertNil(ShelfPhrase(text), text) }
    }

    func testOtherQuestionsAreNotForTheShelf() {
        for text in [
            "", "Show my boards on Pinterest", "How do I bring back the Dock?", "Show me the login flow", "Draw a board about rank and nullity",
            "Open the settings", "Bring back", "Bring it back", "Add a step to the board", "Show me how boards work", "What is on my boards today?",
            "Bring back the rank nullity board and add a line about the image", "Why did they bring back the old board?",
            "Show me the board again but simpler", "Open the chart", "Open the last sheet", "Show me the chart again", "Show me the board members",
            "Show me the sales chart", "Show again", "Open", "Show me",
        ] { XCTAssertNil(ShelfPhrase(text), text) }
    }
}
