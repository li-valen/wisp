import WispCanvas
import WispVisuals
import XCTest
@testable import Wisp

/// What Claude is told about an open board, and where a board goes.
final class BoardTests: XCTestCase {
    private func board(_ lines: [String]) -> Board {
        var splitter = ReplySplitter()
        let pieces = splitter.feed(lines.joined(separator: "\n") + "\n") + splitter.finish()
        return pieces.reduce(Board()) { if case let .draw(command) = $1 { $0.applying(command) } else { $0 } }
    }

    private lazy var login = board([
        "@board flow \"Logging in\"", "@node a \"You sign in\" start", "@node b \"Say \\\"hi\\\" \\\\ ok?\" decision", "@edge a b \"next\"",
        "@group g \"Server side\" a b", "@focus b",
    ])

    func testABoardAsTextMakesTheSameBoardAgain() {
        let boards = [
            login,
            board(["@board chart \"Sales, $\"", "@bar \"March\" 42", "@bar \"April\" -3.5", "@focus \"April\""]),
            board(["@board chart \"Cars\"", "@axis \"Weight, kg\" \"Price, $\"", "@dot \"Van\" 1200 0.25"]),
            board(["@board compare \"Memory or storage\"", "@col \"Memory\"", "@item \"Fast\"", "@col \"Storage\"", "@item \"Big\""]),
            board(["@board timeline \"Space\"", "@node a \"1957: Sputnik\"", "@node b \"1969: Moon\" result"]),
        ]
        for original in boards {
            XCTAssertTrue(original.hasContent)
            XCTAssertEqual(board(BoardText.lines(of: original)), original)
        }
    }

    /// Claude gets the LaTeX of a board of math, as it wrote it.
    func testABoardOfMathAsTextIsItsOwnLines() {
        let lines = ["@board math \"The kernel\"", "@math \"T(u + v) = T(u) + T(v)\" \"$T$ is linear\"", "@math \"= 0\"", "@focus 2"]
        var splitter = AnswerSplitter()
        let board = (splitter.feed(lines.joined(separator: "\n")) + splitter.finish()).reduce(LiveVisual()) { $0.applying($1) }
        XCTAssertTrue(board.hasContent)
        XCTAssertEqual(BoardText.lines(of: board), lines)
        for question in ["Why is the second line true?", "What does linear mean here and why does it matter for this"] {
            XCTAssertTrue(isAbout(board, question), question)
        }
        XCTAssertFalse(isAbout(board, "Who won the match yesterday?"))
    }

    func testAQuestionAboutTheBoardIsRecognized() {
        for question in [
            "Add a step after this", "What does the second one mean?", "Why does the server do that?", "Explain the decision box again",
            "Can you make it simpler", "Was passiert auf der Server Seite genau und warum dauert das lange",
        ] { XCTAssertTrue(isAbout(LiveVisual(ink: login), question), question) }
        for question in [
            "Who won the match yesterday?", "Where is the Safari download folder?", "How do I print a page on my Mac in black and white?",
        ] { XCTAssertFalse(isAbout(LiveVisual(ink: login), question), question) }
    }

    private func isAbout(_ board: LiveVisual, _ question: String) -> Bool { BoardQuestion.subject(of: question, among: [board]) != nil }

    func testTheTitleCountsMoreThanWhatIsOnABoard() {
        let token = LiveVisual(ink: board(["@board flow \"Token\"", "@node a \"After the login\"", "@node b \"What does it hold?\""]))
        let signIn = LiveVisual(ink: board(["@board flow \"Login\"", "@node a \"Token is made\""]))
        for boards in [[token, signIn], [signIn, token]] {
            func title(_ question: String) -> String? { BoardQuestion.subject(of: question, among: boards).map { boards[$0].title } }
            XCTAssertEqual(title("Change the first step of the login"), "Login")
            XCTAssertEqual(title("Where does the token go?"), "Token")
            XCTAssertEqual(title("What does this step do?"), boards[1].title, "Words that are everywhere name nothing")
            XCTAssertNil(title("Who won the match yesterday?"))
        }
    }

    func testClaudeHearsOfTheOtherBoards() {
        let note = BoardText.note(for: LiveVisual(ink: login), besides: ["Say \"hi\"", "", "Token"])
        XCTAssertTrue(note.hasPrefix(BoardText.note(for: LiveVisual(ink: login)) + "\nAlso open: \"Say \\\"hi\\\"\", \"Token\"."), note)
        XCTAssertFalse(BoardText.note(for: LiveVisual(ink: login)).contains("Also open"))
    }

    /// "Save this board" is a click for the person, and Claude has to know which one.
    func testClaudeHearsWhatTheButtonsAboveABoardDo() {
        let note = BoardText.note(for: LiveVisual(ink: login))
        for word in ["save it as a picture", "copy it", "LaTeX", "pin it", "close it"] { XCTAssertTrue(note.contains(word), word) }
        XCTAssertLessThanOrEqual(BoardText.buttons.split(separator: " ").count, 30)
    }

    // MARK: Placement

    private let laptop = Display(frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visibleFrame: CGRect(x: 0, y: 60, width: 1440, height: 810))
    private let monitor = Display(
        frame: CGRect(x: 1440, y: -180, width: 1920, height: 1080), visibleFrame: CGRect(x: 1440, y: -180, width: 1920, height: 1055)
    )

    func testABoardOpensBesideWhatIsBeingDiscussed() throws {
        let size = CGSize(width: 640, height: 420), reserve = CGSize(width: 696, height: 594)
        for x in stride(from: 40.0, to: 1400, by: 90) {
            for y in stride(from: 80.0, to: 850, by: 70) {
                let mark = CGRect(x: x - 60, y: y - 40, width: 120, height: 80)
                let frame = try XCTUnwrap(BoardPlacement(displays: [laptop], keepClear: [mark]).opening(for: size, upTo: reserve))
                XCTAssertFalse(frame.intersects(mark), "\(mark)")
                XCTAssertTrue(laptop.visibleFrame.contains(frame))
                XCTAssertEqual(frame.size, size)
            }
        }
    }

    func testAnotherDisplayIsUsedWhenThisOneIsAllBeingDiscussed() throws {
        let everything = laptop.visibleFrame.insetBy(dx: 60, dy: 60)
        let size = CGSize(width: 640, height: 420)
        let both = try XCTUnwrap(BoardPlacement(displays: [laptop, monitor], keepClear: [everything]).opening(for: size, upTo: size))
        XCTAssertTrue(monitor.visibleFrame.contains(both))
        let only = try XCTUnwrap(BoardPlacement(displays: [laptop], keepClear: [everything]).opening(for: size, upTo: size))
        XCTAssertTrue(laptop.visibleFrame.contains(only), "It has to go somewhere")
    }

    func testAGrowingBoardKeepsItsCornerUntilItWouldLeaveTheScreen() {
        let placement = BoardPlacement(displays: [laptop], keepClear: [])
        let frame = CGRect(x: 700, y: 400, width: 300, height: 200)
        let grown = placement.resized(frame, to: CGSize(width: 500, height: 420), isHandPlaced: false)
        XCTAssertEqual(CGPoint(x: grown.minX, y: grown.maxY), CGPoint(x: frame.minX, y: frame.maxY))
        let large = placement.resized(frame, to: CGSize(width: 900, height: 700), isHandPlaced: false)
        XCTAssertTrue(laptop.visibleFrame.contains(large))
    }

    func testABoardTheUserMovedIsNotMovedAside() {
        let frame = CGRect(x: 100, y: 200, width: 600, height: 400)
        let placement = BoardPlacement(displays: [laptop], keepClear: [CGRect(x: 200, y: 300, width: 100, height: 60)])
        XCTAssertEqual(placement.resized(frame, to: frame.size, isHandPlaced: true), frame)
        XCTAssertNotEqual(placement.resized(frame, to: frame.size, isHandPlaced: false), frame)
    }
}
