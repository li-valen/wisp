import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Which text a sentence about copying means. A wrong one takes away what was on the clipboard, so in doubt Claude gets the sentence.
@MainActor
final class CopyWhichTests: LaTeXTestCase {
    private static let ports = """
    @board text "Free a port"
    @text "See it:"
    @code "lsof -i:3000"
    @text "End it:"
    @code "cd ~ && \\"
    @code "  kill -9 $PID"
    @text "Last words here."

    """

    private func say(_ sentence: String, _ app: AppState, board: OpenBoard? = nil) -> OwnAnswer? {
        app.ownAnswer(to: Sentence(text: sentence, board: board))
    }

    func testAnOldTextIsNotWhatIsMeant() async throws {
        let app = try app()
        open(Self.ports, on: app)
        open("The capital of Peru is Lima.", on: app)
        for sentence in [
            "Copy the code", "Copy this email", "Copy my email", "Copy the message", "Copy this code", "Copy this text",
            "Copy this post", "Copy this sheet", "Copy my notes", "Copy the reply", "Copy the last command", "Copy the text",
        ] {
            XCTAssertNil(say(sentence, app), sentence)
        }
        XCTAssertEqual(pasted, Self.before)
        app.lastReply = "The capital of Peru is Lima."
        XCTAssertEqual(say("Copy your answer", app), .says("Copied."))
        XCTAssertEqual(pasted, app.lastReply, "and not what was written before it")
        XCTAssertEqual(say("Copy this text", app, board: app.drawings.boards[0]), .says("Copied."), "it is pointed at")
        XCTAssertEqual(say("Copy that board", app), .says("Copied."), "nothing else is a board")
        await app.shutdown()
    }

    func testATextThatWasJustWrittenHasManyNames() async throws {
        let app = try app()
        open(Self.ports, on: app)
        for sentence in ["Copy your answer", "Copy this email", "Copy my notes", "Copy the text", "Copy that sheet", "Copy your last answer"] {
            XCTAssertEqual(say(sentence, app), .says("Copied."), sentence)
            XCTAssertEqual(pasted?.hasSuffix("Last words here."), true, sentence)
        }
        await app.shutdown()
    }

    func testTheLastCommandIsTheLastOne() async throws {
        let app = try app()
        open(Self.ports, on: app)
        let last = "cd ~ && \\\n  kill -9 $PID"
        for (sentence, words, text) in [
            ("Copy the last command", "Copied.", last), ("Copy the last line of code", "Copied.", last),
            ("Copy the command", "Copied the last one.", last), ("Copy that line of code", "Copied the last one.", last),
            ("Copy the commands", "Copied both.", "lsof -i:3000\n" + last), ("Copy the code", "Copied both.", "lsof -i:3000\n" + last),
        ] {
            XCTAssertEqual(say(sentence, app), .says(words), sentence)
            XCTAssertEqual(pasted, text, sentence)
        }
        pasteboard.clearContents()
        for sentence in ["Copy the last paragraph", "Copy this paragraph", "Copy the last line", "Copy the last step", "Copy the last message"] {
            XCTAssertNil(say(sentence, app), sentence)
        }
        XCTAssertNil(pasted)
        await app.shutdown()
    }

    func testABoardThatIsPointedAtIsNotSwappedForAnother() async throws {
        let app = try app()
        open(Self.flow, on: app)
        open(Self.ports, on: app)
        let chart = app.drawings.boards[0]
        for sentence in ["Copy the text", "Copy the code", "Copy the reply", "Copy the command"] { XCTAssertNil(say(sentence, app, board: chart), sentence) }
        XCTAssertEqual(pasted, Self.before)
        for sentence in ["Copy that", "Copy this"] {
            pasteboard.clearContents()
            XCTAssertEqual(say(sentence, app, board: chart), .done, sentence)
            try await eventually("the picture of the chart") { pasteboard.data(forType: .png) != nil }
            XCTAssertNil(pasted)
        }
        await app.shutdown()
    }

    /// The button does what the sentence does, whichever sheet it is above.
    func testTheButtonCopiesAllOfAText() async throws {
        let app = try app()
        open("@board text \"Trip\"\n" + (1 ... 60).map { "@text \"- Thing \($0)\"\n" }.joined(), on: app)
        for board in app.drawings.boards {
            pasteboard.clearContents()
            let problem = await app.drawings.export(board.id, .copy)
            XCTAssertNil(problem)
            XCTAssertEqual(pasted, (1 ... 60).map { "- Thing \($0)" }.joined(separator: "\n"), "a list has no gap in it")
        }
        await app.shutdown()
    }
}
