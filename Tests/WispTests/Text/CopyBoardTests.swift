import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Getting what is on a board onto the clipboard, by voice and with the button. The pasteboard is one of the test's own.
@MainActor
final class CopyBoardTests: LaTeXTestCase {
    private static let command = "@board text \"Free a port\"\n@text \"This ends what listens there:\"\n@code \"lsof -ti:3000 | xargs kill\""

    private func say(_ sentence: String, _ app: AppState, board: OpenBoard? = nil, isAboutScreen: Bool = false) -> OwnAnswer? {
        app.ownAnswer(to: Sentence(text: sentence, board: board, isAboutScreen: isAboutScreen))
    }

    func testABoardOfTextIsCopiedAsText() async throws {
        let app = try app()
        open(ShelfFixture.text, on: app)
        try await ask(app, "Copy that")
        XCTAssertEqual(heard.all, ["Copied."])
        XCTAssertEqual(pasted, #"""
        Hi Anna,

        Friday at ten works for me. I will bring:

        - the "old" drafts
        - $5 for coffee

        Before that
        1. Pull the branch
        2. Run this, so that T is up to date:

        cd ~/work && \
          swift test --filter "Anna"  # costs $0

        Best,
        Robin
        """#)
        XCTAssertNil(pasteboard.data(forType: .png), "text and not a picture")
        XCTAssertEqual(StubAPI.questions.count, 0)
        for sentence in ["Copy that board", "Copy the reply", "Can you copy your answer to my clipboard?"] { XCTAssertEqual(say(sentence, app), .says("Copied."), sentence) }
        await app.shutdown()
    }

    func testTheButtonGivesTheTextToo() async throws {
        let app = try app()
        open(Self.command, on: app)
        let problem = await app.drawings.export(app.drawings.boards[0].id, .copy)
        XCTAssertNil(problem)
        XCTAssertEqual(pasted, "This ends what listens there:\n\nlsof -ti:3000 | xargs kill")
        await app.shutdown()
    }

    func testOnlyTheCommandGoesIntoATerminal() async throws {
        let app = try app()
        open(Self.command, on: app)
        XCTAssertEqual(say("Copy the command", app), .says("Copied."))
        XCTAssertEqual(pasted, "lsof -ti:3000 | xargs kill")
        open("@clear\n" + ShelfFixture.flow, on: app)
        XCTAssertNil(say("Copy the command", app), "no board has one")
        await app.shutdown()
    }

    func testATextOnTwoBoardsIsCopiedWhole() async throws {
        let app = try app()
        open("@board text \"Trip\"\n" + (1 ... 60).map { "@text \"\($0). Thing\"" }.joined(separator: "\n"), on: app)
        XCTAssertEqual(app.drawings.boards.count, 2)
        XCTAssertEqual(say("Copy the list", app), .says("Copied."))
        XCTAssertEqual(pasted?.components(separatedBy: "\n").filter { !$0.isEmpty }, (1 ... 60).map { "\($0). Thing" })
        await app.shutdown()
    }

    func testWhatIsMissingIsSaid() async throws {
        let app = try app()
        open("@board text \"T\"\n@text \"a\"\n@code broken\n@text \"b\"", on: app)
        XCTAssertEqual(say("Copy that", app), .says("One line did not come through. The rest is copied."))
        XCTAssertEqual(pasted, "a\n\nb")
        let problem = await app.drawings.export(app.drawings.boards[0].id, .copy)
        XCTAssertEqual(problem, "One line did not come through. The rest is copied.")
        await app.shutdown()
    }

    // MARK: Which one, and whether it is one at all

    func testAnotherKindOfBoardIsCopiedAsAPicture() async throws {
        let app = try app()
        open(Self.flow, on: app)
        try await ask(app, "Copy that board")
        XCTAssertEqual(heard.all, ["Copied."])
        XCTAssertNotNil(pasteboard.data(forType: .png))
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testThatIsOnlyABoardWhenATextWasWrittenLast() async throws {
        let app = try app()
        XCTAssertNil(say("Copy that board", app), "there is none")
        open(Self.flow, on: app)
        XCTAssertNil(say("Copy that", app), "it may be on the screen")
        open(ShelfFixture.text, on: app)
        XCTAssertNil(say("Copy that", app, isAboutScreen: true), "something on the screen was circled")
        open("Fine as it is.", on: app)
        XCTAssertNil(say("Copy that", app), "the last answer wrote nothing")
        XCTAssertEqual(pasted, Self.before)
        XCTAssertEqual(say("Copy that", app, board: app.drawings.boards[1]), .says("Copied."), "but it is pointed at")
        XCTAssertNil(say("Copy the text", app), "that can be on the screen, too")
        await app.shutdown()
    }

    func testThePointerDecidesWhichBoard() async throws {
        let app = try app()
        open(Self.command, on: app)
        open(ShelfFixture.text, on: app)
        XCTAssertEqual(say("Copy that board", app, board: app.drawings.boards[0]), .says("Copied."))
        XCTAssertEqual(pasted?.hasSuffix("kill"), true)
        XCTAssertEqual(say("Copy that board", app), .says("Copied."))
        XCTAssertEqual(pasted?.hasPrefix("Hi Anna"), true)
        await app.shutdown()
    }

    func testATextHasNoLaTeX() async throws {
        let app = try app()
        open(Self.command, on: app)
        try await ask(app, "Copy that as LaTeX")
        XCTAssertEqual(heard.all, ["There is no math on this board."])
        open(ShelfFixture.text, on: app)
        XCTAssertEqual(say("Copy that board as LaTeX", app, board: app.drawings.boards.last), .says("The formulas on this board sit among words, and that has no LaTeX form."))
        XCTAssertEqual(pasted, Self.before)
        XCTAssertNil(app.drawings.boards.last?.board.latexKind, "so there is no button for it")
        await app.shutdown()
    }

    func testACopiedTextOutlivesTheConversation() async throws {
        let app = try app()
        open(ShelfFixture.text, on: app)
        XCTAssertEqual(app.shelf.forgettable.deleted.count, 1)
        XCTAssertEqual(say("Copy that", app), .says("Copied."))
        XCTAssertEqual(app.shelf.forgettable.deleted.count, 0)
        await app.shutdown()
    }
}
