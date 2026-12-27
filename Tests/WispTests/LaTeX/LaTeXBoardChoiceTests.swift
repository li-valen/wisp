import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Which of the open boards is copied, and what Wisp says about it.
@MainActor
final class LaTeXBoardChoiceTests: LaTeXTestCase {
    private static let fromScreen = "@board math \"LaTeX\"\n@math \"x = 1\"\nThere it is."

    /// Copies without Claude, and returns what was said. A setup that keeps Claude away would fail the question.
    private func copy(_ app: AppState, _ question: String, file: StaticString = #filePath, line: UInt = #line) async throws -> String {
        let asked = StubAPI.questions.count, said = heard.all.count
        try await ask(app, question)
        XCTAssertEqual(StubAPI.questions.count, asked, "\(question) went to Claude", file: file, line: line)
        return heard.all.dropFirst(said).joined(separator: " ")
    }

    func testTheBoardThatWasNamedIsCopied() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        open(Self.diagram, on: app)
        XCTAssertEqual(app.drawings.boards.count, 2)
        for question in ["Copy the derivation as LaTeX", "Copy the proof as LaTeX", "Copy the equations as LaTeX"] {
            let said = try await copy(app, question)
            XCTAssertEqual(said, "Copied “Sums stay in the kernel”.")
            XCTAssertEqual(pasted, Self.copied, question)
        }
        for question in ["Copy the diagram as LaTeX", "Copy the commutative diagram as LaTeX", "Copy the exact sequence as LaTeX", "Copy that as LaTeX"] {
            let said = try await copy(app, question)
            XCTAssertEqual(said, "Copied “One map”.")
            XCTAssertEqual(pasted, Self.copiedDiagram, question)
        }
        await app.shutdown()
    }

    func testABoardOfShapesDoesNotHideTheMathBesideIt() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        open(Self.flow, on: app)
        let named = try await copy(app, "Copy the derivation as LaTeX")
        XCTAssertEqual(named, "Copied.", "There is only one with math")
        XCTAssertEqual(pasted, Self.copied)
        let any = try await copy(app, "Copy that as LaTeX")
        XCTAssertEqual(any, "Copied.")
        await app.shutdown()
    }

    /// Without "this", the name of what Wisp drew is enough, and Claude would take seconds to draw the same board again.
    func testNamingOneThingCopiesTheBoardAtOnce() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        for question in ["Copy the formula as LaTeX", "Copy the equation as LaTeX"] {
            pasteboard.clearContents()
            let said = try await copy(app, question)
            XCTAssertEqual(said, "Copied the whole board.", "It has two lines")
            XCTAssertEqual(pasted, Self.copied, question)
        }
        for question in ["Copy your answer as LaTeX", "Copy the result as LaTeX", "Copy the row reduction as LaTeX", "Copy both boards as LaTeX"] {
            pasteboard.clearContents()
            let said = try await copy(app, question)
            XCTAssertEqual(said, "Copied.")
            XCTAssertEqual(pasted, Self.copied, question)
        }
        await app.shutdown()
    }

    /// A diagram that no board shows is one on the screen, and "copy this formula" always is.
    func testWhatNoBoardShowsIsReadFromTheScreen() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        StubAPI.answer = [Self.fromScreen]
        for (count, question) in ["Copy the diagram as LaTeX", "Copy this formula as LaTeX", "Copy the formula on the slide as LaTeX"].enumerated() {
            try await ask(app, question)
            XCTAssertEqual(StubAPI.questions.count, count + 1, question)
            XCTAssertTrue(try asked().contains(LaTeXNote.rules), question)
            XCTAssertEqual(pasted, "x = 1", question)
        }
        await app.shutdown()
    }

    func testAllBoardsAtOnce() async throws {
        let app = try app()
        open("@board math \"Eigenvalues\"\n@math \"Tv = 2v\"", on: app)
        open(Self.diagram, on: app)
        let both = try await copy(app, "Copy both boards as LaTeX")
        XCTAssertEqual(both, "Copied both boards.")
        XCTAssertEqual(pasted, "\\[ Tv = 2v \\]\n\n" + Self.copiedDiagram)
        open("@board math \"D\"\n@math \"a = \\frac{b}{\"", on: app)
        let broken = try await copy(app, "Copy all the boards as LaTeX")
        XCTAssertEqual(broken, "“D”: Line 1 looks wrong, so nothing was copied.")
        await app.shutdown()
    }

    // MARK: The pointer

    /// The pictures never show Wisp's windows, so Claude would read what lies behind the board.
    func testThisIsTheBoardWhenThePointerIsOnIt() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        open(Self.diagram, on: app)
        let frames = app.drawings.boards.map(\.frame)
        for question in ["Give me the LaTeX for this", "Turn this into LaTeX", "Give me that in LaTeX", "Copy that as LaTeX", "LaTeX this"] {
            for (frame, latex) in zip(frames, [Self.copied, Self.copiedDiagram]) {
                pointer = CGPoint(x: frame.midX, y: frame.midY)
                _ = try await copy(app, question)
                XCTAssertEqual(pasted, latex, question)
            }
        }
        pointer = CGPoint(x: frames[0].midX, y: frames[0].midY)
        let part = try await copy(app, "Copy this formula as LaTeX")
        XCTAssertEqual(part, "Copied all of “Sums stay in the kernel”.")
        // The name wins over the pointer.
        _ = try await copy(app, "Copy that diagram as LaTeX")
        XCTAssertEqual(pasted, Self.copiedDiagram)
        // Another place on the screen is meant.
        StubAPI.answer = [Self.fromScreen]
        try await ask(app, "Give me the LaTeX for the first formula on this page")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// Another board must not be copied in place of the one that is meant, and what was on the clipboard must not go for nothing.
    func testABoardWithoutMathUnderThePointerIsNotSwappedForAnotherOne() async throws {
        let app = try app()
        for stream in [Self.derivation, Self.flow, ShelfFixture.plane] { open(stream, on: app) }
        let (flow, plane) = (app.drawings.boards[1].frame, app.drawings.boards[2].frame)
        for (frame, words) in [(flow, "There is no math on this board."), (plane, "A moving plane has no LaTeX form.")] {
            pointer = CGPoint(x: frame.midX, y: frame.midY)
            for question in ["Copy this board as LaTeX", "Copy that as LaTeX", "Give me the LaTeX for this"] {
                let said = try await copy(app, question)
                XCTAssertTrue(said.hasPrefix(words), "\(question): \(said)")
                XCTAssertEqual(pasted, Self.before, question)
            }
        }
        pointer = CGPoint(x: flow.midX, y: flow.midY)
        let diagram = try await copy(app, "Copy this diagram as LaTeX")
        XCTAssertEqual(diagram, "There is no math on this board.", "Boxes and arrows are a diagram, too")
        for question in ["Copy the derivation as LaTeX", "Copy both boards as LaTeX"] {
            pasteboard.clearContents()
            _ = try await copy(app, question)
            XCTAssertEqual(pasted, Self.copied, "\(question): this names it")
        }
        await app.shutdown()
    }

    /// By the time that the words are recognized, the hand may be somewhere else.
    func testThePointerCountsWhereItWasWhenTheKeysWereLetGo() async throws {
        let app = try app(hearing: SpokenScript(timedWords: [
            .init("Turn", 60...120), .init("this", 130...200), .init("into", 210...260), .init("LaTeX", 270...400),
        ]))
        open(Self.derivation, on: app)
        let frame = try XCTUnwrap(app.drawings.boards.first?.frame)
        pointer = CGPoint(x: frame.midX, y: frame.midY)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        pointer = CGPoint(x: frame.minX - 50, y: frame.minY - 50)
        try await eventually("it spoke") { app.phase == .idle && !heard.all.isEmpty }
        XCTAssertEqual(pasted, Self.copied)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    // MARK: What was asked for besides

    func testWithoutTheReasons() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        _ = try await copy(app, "Copy that as LaTeX without the reasons, so I can paste it into Overleaf")
        XCTAssertEqual(pasted, "\\begin{align*}\n  T(u + v) &= T(u) + T(v) \\\\\n  &= 0 + 0\n\\end{align*}")
        await app.shutdown()
    }

    /// Whoever asked for a copy and got none must not paste something old.
    func testACopyThatIsNotUnderstoodIsSaid() async throws {
        let app = try app()
        open(Self.derivation, on: app)
        StubAPI.answer = ["The kernel is closed under sums."]
        try await ask(app, "Prove that the kernel is a subspace and copy it as LaTeX")
        XCTAssertEqual(heard.all, ["The kernel is closed under sums.", "Nothing was copied. Just say: copy that as LaTeX."])
        XCTAssertFalse(try asked().contains(LaTeXNote.rules))
        XCTAssertFalse(app.lastReply.contains("copied"), "Claude must not learn to say that")
        XCTAssertEqual(pasted, Self.before)
        await app.shutdown()
    }

    /// Claude would be told to copy the problem and to leave out the reasons.
    func testWorkThatIsStillToBeDoneIsAnOrdinaryQuestion() async throws {
        let app = try app()
        StubAPI.answer = ["@board math \"Solution\"\n@math \"x = 2\" \"divide by 3\"\nThat is it."]
        for question in ["Do this problem in LaTeX", "Give me the proof of this in LaTeX", "Give me the proof in LaTeX"] {
            app.drawings.forget()
            try await ask(app, question)
            XCTAssertEqual(try asked(), question)
            XCTAssertEqual(heard.all.suffix(2).joined(separator: " "), "That is it. For the LaTeX of it, say: copy that as LaTeX.")
            XCTAssertFalse(app.lastReply.contains("LaTeX"), "Claude must not learn to say that")
            XCTAssertEqual(pasted, Self.before, question)
        }
        StubAPI.answer = ["It is two."]
        try await ask(app, "Give me the answer to this in LaTeX")
        XCTAssertEqual(heard.all.last, "It is two.", "There is nothing to copy")
        // With a proof on the board, that one is meant.
        app.drawings.forget()
        open("@board math \"Solution\"\n@math \"x = 2\" \"divide by 3\"", on: app)
        _ = try await copy(app, "Give me the proof in LaTeX")
        XCTAssertEqual(pasted, "x = 2")
        await app.shutdown()
    }

    // MARK: The button

    /// It copies the board that it belongs to, whichever is the newest.
    func testTheButtonAboveABoardCopiesThatBoard() async throws {
        let app = try app()
        open(Self.diagram, on: app)
        open(Self.derivation, on: app)
        let (diagram, lines) = (app.drawings.boards[0], app.drawings.boards[1])
        for (board, text) in [(diagram, Self.copiedDiagram), (lines, Self.copied)] {
            let problem = await app.drawings.export(board.id, .latex)
            XCTAssertNil(problem, "A check mark is enough")
            XCTAssertEqual(pasted, text)
        }
        await app.shutdown()
    }

    func testTheButtonSaysWhatTheCopyLacks() async throws {
        let app = try app()
        open("@board math \"F\"\n@math \"T(0) = 0\"\n@math \"\\frac{1}{\"\n@math \"x = 1\"", on: app)
        let problem = await app.drawings.export(app.drawings.boards[0].id, .latex)
        XCTAssertEqual(problem, "Line 2 looks wrong, so I left it out. The rest is copied.")
        XCTAssertNotEqual(pasted, Self.before)
        await app.shutdown()
    }

    func testOnlyABoardWithMathHasTheButton() throws {
        let app = try app()
        for (stream, hasMath) in [(Self.derivation, true), (Self.diagram, true), (Self.flow, false), (ShelfFixture.plane, false)] {
            open(stream, on: app)
            XCTAssertEqual(try XCTUnwrap(app.drawings.boards.last).board.latexKind != nil, hasMath, stream)
        }
        XCTAssertEqual(BoardButtons.width(hasLaTeX: true) - BoardButtons.width(hasLaTeX: false), BoardButtons.button.width + BoardButtons.gap)
    }

    /// Like a board that was copied as a picture.
    func testABoardThatWasCopiedStaysOnTheShelf() async throws {
        let app = try app()
        for (title, copies) in [("Loose", false), ("By voice", true), ("By click", true)] {
            open("@board math \"\(title)\"\n@math \"x = 1\"", on: app)
            guard copies else { continue }
            if title == "By voice" { _ = try await copy(app, "Copy that as LaTeX") } else { _ = await app.drawings.export(app.drawings.boards[2].id, .latex) }
        }
        app.clearHistory()
        XCTAssertEqual(Set(app.shelf.entries.map(\.title)), ["By voice", "By click"])
        await app.shutdown()
    }

    /// Both features know this board, and each keeps what the other one needs.
    func testABoardFromTheShelfIsCopiedWithWhatItLacked() async throws {
        let app = try app()
        open("@board math \"Two lines\"\n@math \"x = 1\"\n@math \"= 2\" by the lemma\n", on: app)
        let board = try XCTUnwrap(app.drawings.boards.first)
        XCTAssertEqual(board.lostLines, 1)
        app.drawings.close(board.id)
        app.ask("Bring back the two lines board")
        XCTAssertEqual(app.drawings.boards.map(\.lostLines), [1])
        let words = try await copy(app, "Copy that as LaTeX")
        XCTAssertEqual(words, "Copied. One line of it never arrived.")
        XCTAssertEqual(pasted, "x = 1")
        await app.shutdown()
    }
}
