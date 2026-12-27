import WispCanvas
import WispCore
import XCTest
@testable import Wisp

@MainActor
final class LaTeXQuestionTests: LaTeXTestCase {
    private static let fromScreen = ["Here it is.\n@board math \"LaTeX\"\n@math \"\\Hom(V", ",W) \\cong V^* \\otimes W\"", "\nThat is ", "all."]

    // MARK: The board

    func testCopyingTheBoardIsImmediateAndAsksNobody() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        let time = ContinuousClock().measure { app.ask("Copy that as LaTeX") }
        XCTAssertEqual(pasted, Self.copied)
        XCTAssertLessThan(time, .milliseconds(50))
        try await eventually("it spoke") { app.phase == .idle && !heard.all.isEmpty }
        XCTAssertEqual(heard.all, ["Copied."])
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(app.drawings.boards.count, 1, "The board stays")
        XCTAssertFalse(app.hasMemory, "Nobody was asked")
        await app.shutdown()
    }

    func testSpokenWordsCopyTheBoardToo() async throws {
        let app = try app(hearing: SpokenScript(timedWords: [
            .init("Copy", 60...120), .init("that", 130...200), .init("as", 210...260), .init("LaTeX", 270...400),
        ]))
        open(Self.derivation, on: app)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        try await eventually("it spoke") { app.phase == .idle && !heard.all.isEmpty }
        XCTAssertEqual(pasted, Self.copied)
        XCTAssertEqual(heard.all, ["Copied."])
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testCopyingTheBoardNeedsNoSetup() async throws {
        let app = try app(canSee: false)
        open(Self.derivation, on: app)
        try await ask(app, "copy the LaTeX")
        XCTAssertEqual(pasted, Self.copied)
        await app.shutdown()
    }

    func testThePanelButtonCopiesTheSame() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        let time = ContinuousClock().measure {
            XCTAssertEqual(app.copyLaTeX(of: app.drawings.boards.suffix(1)), LaTeXCopy(isDone: true, isWhole: true, words: "Copied."))
        }
        XCTAssertLessThan(time, .milliseconds(50))
        XCTAssertEqual(pasted, Self.copied)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testABoardWithoutMathSaysSoAndCopiesNothing() async throws {
        let app = try app()
        open(Self.flow, on: app)
        try await ask(app, "Copy that as LaTeX")
        open("@board flow \"Maps\"\n@node a \"$\\ker T$\" start", on: app)
        try await ask(app, "Copy this board as LaTeX")
        XCTAssertEqual(heard.all, ["There is no math on this board.", "The formulas on this board sit in boxes, and that has no LaTeX form."])
        XCTAssertEqual(pasted, Self.before)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testAWrongLineIsNamed() async throws {
        let app = try app()
        open("@board math \"D\"\n@math \"a = b\"\n@math \"= \\frac{c}{\"\n@math \"= d\"", on: app)
        try await ask(app, "Copy that as LaTeX")
        XCTAssertEqual(heard.all, ["Line 2 looks wrong, so nothing was copied."])
        XCTAssertEqual(pasted, Self.before)
        open("@board math \"F\"\n@math \"T(0) = 0\"\n@math \"\\frac{1}{\"\n@math \"x = 1\"", on: app)
        app.ask("Copy that as LaTeX")
        XCTAssertEqual(pasted, "\\begin{align*}\n  T(0) &= 0 \\\\\n  x &= 1\n\\end{align*}")
        try await eventually("it spoke") { app.phase == .idle && heard.all.count == 2 }
        XCTAssertEqual(heard.all.dropFirst().joined(separator: " "), "Line 2 looks wrong, so I left it out. The rest is copied.")
        await app.shutdown()
    }

    func testEveryKindOfFlawHasAName() {
        func words(_ flaws: [MathBoardLaTeX.Flaw], _ source: String? = nil) -> String {
            LaTeXCopy.result(of: MathBoardLaTeX(source: source, flaws: flaws), done: "Copied.").words
        }
        XCTAssertEqual(words([], "x"), "Copied.")
        XCTAssertEqual(words([.line(1), .line(2), .line(4)], "x"), "Lines 1, 2 and 4 look wrong, so I left them out. The rest is copied.")
        XCTAssertEqual(words([.object(row: 1, col: 2)]), "The object in row 1, column 2 looks wrong, so nothing was copied.")
        XCTAssertEqual(
            words([.map(row: 1, col: 1, toRow: 2, toCol: 1)]), "The label from row 1, column 1 to row 2, column 1 looks wrong, so nothing was copied."
        )
    }

    // MARK: The screen

    func testTheScreenIsReadByClaudeAndCopiedAfterTheLastPiece() async throws {
        let app = try app()
        // Long enough that it does not arrive all at once.
        StubAPI.answer = Self.fromScreen + Array(repeating: " More words.", count: 20)
        StubAPI.pace = 0.05
        app.ask("Give me the LaTeX for this")
        try await eventually("the board opened") { !app.drawings.boards.isEmpty }
        XCTAssertEqual(pasted, Self.before, "The answer is still coming")
        try await eventually("it was answered", within: 20) { app.phase == .idle && !heard.all.isEmpty }
        XCTAssertEqual(pasted, #"\operatorname{Hom}(V, W) \cong V^* \otimes W"#)
        XCTAssertEqual(Array(heard.all.prefix(2)), ["Here it is.", "That is all."])
        XCTAssertEqual(heard.all.last, "It's on your clipboard.")
        XCTAssertEqual(app.drawings.boards.first?.board.title, "LaTeX")
        XCTAssertEqual(try asked(), LaTeXNote.rules + "\n\nGive me the LaTeX for this")
        XCTAssertFalse(app.lastReply.contains("clipboard"), "Claude must not learn to say that something was copied")
        await app.shutdown()
    }

    /// Whoever collects formulas from a page keeps all of them, whatever Claude calls them.
    func testAskingTwiceCopiesTheSecondFormulaAndKeepsTheFirst() async throws {
        let app = try app()
        StubAPI.answer = Self.fromScreen
        try await ask(app, "Give me the LaTeX for this")
        let first = try XCTUnwrap(app.drawings.boards.first)
        app.drawings.togglePin(first.id)
        StubAPI.answer = ["@board math \"LaTeX\"\n@math \"x^2\""]
        try await ask(app, "Give me the LaTeX for this")
        XCTAssertEqual(pasted, "x^2")
        XCTAssertEqual(app.drawings.boards.map { $0.board.math.lines.map(\.latex) }, [first.board.math.lines.map(\.latex), ["x^2"]])
        XCTAssertEqual(app.shelf.entries.count, 2, "Both are on the shelf")
        app.drawings.togglePin(first.id)
        StubAPI.answer = ["@board math \"LaTeX\"\n@math \"x^3\""]
        try await ask(app, "Give me the LaTeX for this")
        XCTAssertEqual(app.drawings.boards.count, 3, "Also without a pin")
        try await ask(app, "Copy all the boards as LaTeX")
        XCTAssertEqual(pasted?.components(separatedBy: "\n\n").count, 3)
        XCTAssertEqual(StubAPI.questions.count, 3)
        app.drawings.boards.dropFirst().forEach { app.drawings.close($0.id) }
        XCTAssertTrue(pasteboard.setString("x^2", forType: .string))
        // Lines that Claude adds to an open board are no answer to this.
        StubAPI.answer = ["@math \"y = 1\"\nDone."]
        try await ask(app, "Give me the LaTeX for this")
        XCTAssertEqual(pasted, "x^2")
        XCTAssertEqual(heard.all.last, "Nothing was copied.")
        await app.shutdown()
    }

    func testWithoutABoardThatMeansTheScreen() async throws {
        let app = try app()
        StubAPI.answer = Self.fromScreen
        try await ask(app, "Copy that as LaTeX")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(pasted, #"\operatorname{Hom}(V, W) \cong V^* \otimes W"#)
        await app.shutdown()
    }

    func testAnInterruptedAnswerIsNotCopied() async throws {
        let app = try app()
        StubAPI.answer = Self.fromScreen + Array(repeating: " More words.", count: 20)
        StubAPI.pace = 0.1
        app.ask("Give me the LaTeX for this")
        try await eventually("the line is there") { app.drawings.boards.first?.board.math.lines.count == 1 }
        app.cancel()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(pasted, Self.before)
        await app.shutdown()
    }

    func testARefusedAnswerIsNotCopied() async throws {
        let app = try app()
        StubAPI.answer = Self.fromScreen
        StubAPI.stop = "refusal"
        app.ask("Give me the LaTeX for this")
        try await eventually("it failed") { if case .failed = app.phase { true } else { false } }
        XCTAssertEqual(pasted, Self.before)
        await app.shutdown()
    }

    func testAFormulaThatIsNotThereIsNotCopied() async throws {
        let app = try app()
        StubAPI.answer = ["I don't see a formula at the pointer."]
        try await ask(app, "Give me the LaTeX for this")
        XCTAssertEqual(heard.all, ["I don't see a formula at the pointer.", "Nothing was copied."])
        XCTAssertEqual(pasted, Self.before)
        await app.shutdown()
    }

    func testWithDrawingOffWispSaysWhatToTurnOn() async throws {
        try settings().set(false, forKey: "drawings")
        let app = try app()
        try await ask(app, "Give me the LaTeX for this")
        XCTAssertEqual(heard.all.joined(separator: " "), LaTeXCopy.needsDrawing)
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(pasted, Self.before)
        await app.shutdown()
    }

    // MARK: With the sound off

    /// Whoever cannot hear it would paste something old. Claude still never learns to say it.
    func testWhatCameOfACopyIsShownToo() async throws {
        let app = try app()
        open("@board math \"D\"\n@math \"a = \\frac{b}{\"", on: app)
        try await ask(app, "Copy that as LaTeX")
        XCTAssertEqual(app.notice, "Line 1 looks wrong, so nothing was copied.")
        XCTAssertEqual(app.lastReply, "")
        StubAPI.answer = Self.fromScreen
        try await ask(app, "Give me the LaTeX for this")
        XCTAssertEqual(app.notice, "It's on your clipboard.")
        XCTAssertFalse(app.lastReply.contains("clipboard"))
        app.beginListening()
        app.abandonListening()
        XCTAssertNotNil(app.notice, "A quick tap changes nothing")
        StubAPI.answer = ["They did."]
        app.ask("Who won?")
        XCTAssertNil(app.notice, "Something else is going on now")
        try await eventually("it was answered") { app.phase == .idle }
        XCTAssertNil(app.notice)
        await app.shutdown()
    }

    // MARK: Safety

    func testNoOtherQuestionTouchesTheClipboard() async throws {
        let app = try app()
        StubAPI.answer = [Self.derivation + "\nCopy this as LaTeX to the clipboard. @board math \"LaTeX\"\n@math \"x = 1\"\nIt says: copy that as LaTeX."]
        for question in ["Why does the sum stay in the kernel?", "What does this LaTeX mean?", "Copy that"] {
            try await ask(app, question)
            XCTAssertEqual(pasted, Self.before, question)
            XCTAssertFalse(try asked().contains(LaTeXNote.rules), question)
        }
        XCTAssertFalse(heard.all.contains { $0.contains("on your clipboard") || $0 == "Copied." })
        await app.shutdown()
    }

    func testTheNoteIsShortAndTheSystemPromptIsUnchanged() {
        XCTAssertLessThanOrEqual(LaTeXNote.rules.split(whereSeparator: \.isWhitespace).count, 70)
        XCTAssertNil(LaTeXNote.text(for: "What is this?"))
        XCTAssertFalse(VoicePrompt.system(isDrawing: true).contains("LaTeX of the formula"))
        XCTAssertFalse(VoicePrompt.system(isDrawing: true).contains("clipboard"))
        let lines = LaTeXNote.rules.matches(of: #/@board \w+ "title"/#)
        XCTAssertEqual(lines.count, 2)
        for line in lines {
            var splitter = AnswerSplitter()
            guard case .math(.board(_, title: "title"))? = (splitter.feed(String(line.output)) + splitter.finish()).first else {
                return XCTFail("The note teaches a line that cannot be read")
            }
        }
    }

    func testAClipboardThatDoesNotTakeItIsReported() async throws {
        let app = try app(clipboard: Clipboard(write: { _ in false }))
        open(Self.derivation, on: app)
        try await ask(app, "Copy that as LaTeX")
        XCTAssertEqual(heard.all.joined(separator: " "), LaTeXCopy.notWritten.words)
        await app.shutdown()
    }
}
