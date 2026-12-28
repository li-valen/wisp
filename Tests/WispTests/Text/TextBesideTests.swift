@testable import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// A board shows one kind of thing. What does not belong on it gets a board of its own beside it, and is never hidden.
@MainActor
final class TextBesideTests: LaTeXTestCase {
    private static let deploy = "@board flow \"Deploy\"\n@node a \"Build\" start\n@node b \"Ship\"\n@edge a b\n@code \"swift build\"\n@text \"Run this first\"\n"
    private static let mail = """
    @board text "To Anna"
    @text "Hi Anna,"
    @text "Friday at ten works for me. I will send the old drafts to the server before the others join, so we can decide on the first chapter and check the numbers."
    @text "Best, Robin"

    """

    private func say(_ sentence: String, _ app: AppState) -> OwnAnswer? { app.ownAnswer(to: Sentence(text: sentence)) }
    private func shown(_ app: AppState) -> [String] { app.drawings.boards.map(\.laidOut.spokenSummary) }

    func testACommandUnderAChartStandsBesideIt() async throws {
        let app = try app()
        open(Self.deploy, on: app)
        XCTAssertEqual(shown(app), ["Deploy. Build, leads to Ship. Ship", "Deploy (2). swift build. Run this first"])
        XCTAssertEqual(say("Copy the command", app), .says("Copied."))
        XCTAssertEqual(pasted, "swift build")
        XCTAssertEqual(say("Copy that", app), .says("Copied."))
        XCTAssertEqual(pasted, "swift build\n\nRun this first")
        await app.shutdown()
    }

    func testTheChartGoesOnAfterTheCommand() async throws {
        let app = try app()
        open(Self.deploy + "@node c \"Done\" result\n@edge b c\n@code \"swift test\"\n", on: app)
        XCTAssertEqual(shown(app), [
            "Deploy. Build, leads to Ship. Ship, leads to Done. Done", "Deploy (2). swift build. Run this first. swift test",
        ])
        await app.shutdown()
    }

    /// The chart was drawn last, and the command is still from the same answer.
    func testACommandBeforeAChartIsFound() async throws {
        let app = try app()
        open("@code \"swift build\"\n@node a \"Build\"\n@node b \"Ship\"\n", on: app)
        XCTAssertEqual(app.drawings.boards.count, 2)
        XCTAssertEqual(say("Copy the command", app), .says("Copied."))
        XCTAssertEqual(pasted, "swift build")
        await app.shutdown()
    }

    func testAHeldHintRepeatsNeitherTheChartNorTheCommand() async throws {
        let app = try app()
        open(Self.deploy, on: app)
        let before = app.drawings.boards.map(\.board)
        app.drawings.resume(isDrawing: true)
        _ = app.drawings.words(in: Self.deploy) + app.drawings.finish()
        app.drawings.tellTheRest()  // all of it was heard
        XCTAssertEqual(app.drawings.boards.map(\.board), before)
        await app.shutdown()
    }

    func testMathAndTextAreTwoBoardsAsWell() async throws {
        let app = try app()
        open("@board math \"Sums\"\n@math \"a = b\"\n@text \"In words: they are the same.\"\n@math \"b = c\"\n", on: app)
        XCTAssertEqual(app.drawings.boards.map { $0.board.page != nil }, [false, true])
        XCTAssertEqual(app.drawings.boards.map(\.board.math.lines.count), [2, 0])
        await app.shutdown()
    }

    /// The remark under the formula does not get in the way of what was asked for.
    func testTheLaTeXIsCopiedWithARemarkBesideIt() async throws {
        let app = try app()
        StubAPI.answer = ["@board math \"Sums\"\n@math \"a = b\"\n@text \"In words: they are the same.\"\nHere it is."]
        try await ask(app, "Give me the LaTeX of this formula")
        XCTAssertEqual(app.drawings.boards.count, 2)
        XCTAssertEqual(pasted?.contains("a = b"), true, pasted ?? "nothing")
        XCTAssertEqual(heard.all, ["Here it is.", "It's on your clipboard."])
        await app.shutdown()
    }

    func testANodeThatComesForATextIsSeen() async throws {
        let app = try app()
        open(Self.mail, on: app)
        open("@node z \"Send a code\"\n@node y \"Read it\"\n@edge z y\n", on: app)
        XCTAssertEqual(app.drawings.boards.count, 2)
        XCTAssertTrue(shown(app).last?.contains("Send a code") == true, "\(shown(app))")
        XCTAssertEqual(app.drawings.boards.first?.board.page?.lines.count, 3)
        await app.shutdown()
    }

    func testAChartThatWasClosedDoesNotComeBack() async throws {
        let app = try app()
        _ = app.drawings.begin(question: "x", on: TwoDisplays.pictures(), isDrawing: true)
        _ = app.drawings.words(in: Self.deploy)
        app.drawings.bringsAll()
        app.drawings.close(app.drawings.boards[0].id)
        _ = app.drawings.words(in: "@node c \"Done\"\n@code \"swift test\"\n") + app.drawings.finish()
        app.drawings.tellTheRest()  // all of it was heard
        XCTAssertEqual(shown(app), ["Deploy (2). swift build. Run this first. swift test"])
        await app.shutdown()
    }

    // MARK: Which board a question is about

    /// A mail has dozens of ordinary words, and they name nothing.
    func testAQuestionAboutTheChartIsNotAboutAnOlderMail() {
        let boards = [Self.mail, ShelfFixture.flow].map(ShelfFixture.board)
        for question in [
            "Add a step where they send a code before that", "Why do we need to check the old one?", "Can you decide what happens when it fails?",
            "Add a step before the last one", "What if the numbers are wrong?",
        ] {
            XCTAssertNotEqual(BoardQuestion.subject(of: question, among: boards), 0, question)
        }
        XCTAssertEqual(BoardQuestion.subject(of: "Make the one to Anna shorter", among: boards), 0)
        let plan = ShelfFixture.board("@board text \"Plan\"\n@text \"## Groceries\"\n@text \"- milk\"")
        XCTAssertEqual(BoardQuestion.subject(of: "Add eggs to the groceries", among: [plan, boards[1]]), 0, "a heading is a name, too")
    }
}
