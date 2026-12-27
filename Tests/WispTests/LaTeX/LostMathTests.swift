import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// The math package drops a line that it cannot read, or that is too long or one too many. A copy must not hide that.
@MainActor
final class LostMathTests: LaTeXTestCase {
    private static let long = "= " + String(repeating: "x + ", count: 300) + "1"

    // MARK: Noticing

    private func lost(_ answer: String, every length: Int) -> Int {
        var splitter = AnswerSplitter()
        let cuts = stride(from: 0, to: answer.count, by: length).map { String(answer.dropFirst($0).prefix(length)) }
        let lines = cuts.flatMap { splitter.lines(in: $0) } + splitter.lastLines()
        return lines.filter(\.isLostMath).count
    }

    func testEveryLostLineIsNoticedHoweverTheStreamIsCut() {
        let cases = [
            ("@math \"= c\" because it is", 1), ("@math \"= c", 1), ("@math \"\(Self.long)\"", 1), ("@math", 1), ("@maths \"x\"", 1), ("@Math \"x\"", 1),
            ("@obj a 1 \"A\"", 1), ("@map a", 1), ("@map a b \"f\" squiggly", 1), ("@board math LaTeX", 1), ("  @math x = 1\r", 1),
            ("Here. @math \"= c\" so @math \"= d\"", 1),
            ("@math \"= c\" \"why\"", 0), ("@obj a 1 1 \"A\"\n@map a a", 0), ("@board flow \"F\"\n@node a", 0), ("@commute a b", 0), ("@point 1", 0),
            ("Math is fun. A map of @noon", 0), ("", 0),
        ]
        for (answer, count) in cases {
            for length in [1, 2, 3, 7, 5000] {
                XCTAssertEqual(lost("Look.\n" + answer, every: length), count, "\(answer.prefix(40)) in pieces of \(length)")
                XCTAssertEqual(lost(answer + "\nDone.", every: length), count, "\(answer.prefix(40)) in pieces of \(length)")
            }
        }
    }

    func testLinesPastTheLimitAreLost() {
        let lines = (1 ... 35).map { "@math \"x_{\($0)} = 0\"" }.joined(separator: "\n")
        XCTAssertEqual(lost("@board math \"Many\"\n" + lines, every: 9), 5)
    }

    // MARK: Copies of an answer

    /// What was said at the end of an answer to a question about the screen.
    private func answer(_ lines: [String], board: String = "@board math \"LaTeX\"", _ app: AppState) async throws -> String? {
        StubAPI.answer = ["Here.\n" + ([board] + lines).joined(separator: "\n") + "\nThat is all."]
        try await ask(app, "Give me the LaTeX for this")
        return heard.all.last
    }

    func testAnAnswerThatLostALineIsNotCopied() async throws {
        let app = try app()
        let both = try await answer(["@math \"a = b\"", "@math \"= c\" by the lemma", "@math \"\(Self.long)\"", "@math \"= d\""], app)
        XCTAssertEqual(both, "2 lines did not come through, so nothing was copied. Ask once more.")
        XCTAssertEqual(app.drawings.boards.last?.board.math.lines.count, 2)
        let unquoted = try await answer(["@math \"a = b\"", "@math \"= c\" by the lemma", "@math \"= d\""], app)
        XCTAssertEqual(unquoted, "One line did not come through, so nothing was copied. Ask once more.")
        let tooLong = try await answer(["@math \"a = b\"", "@math \"\(Self.long)\""], app)
        XCTAssertEqual(tooLong, "One line did not come through, so nothing was copied. Ask once more.")
        XCTAssertEqual(pasted, Self.before)
        // The next answer starts anew.
        let whole = try await answer(["@math \"a = b\"", "@math \"= d\""], app)
        XCTAssertEqual(whole, "It's on your clipboard.")
        XCTAssertEqual(pasted, "\\begin{align*}\n  a &= b \\\\\n  &= d\n\\end{align*}")
        await app.shutdown()
    }

    func testMoreLinesThanABoardHoldsAreNotCopied() async throws {
        let app = try app()
        let full = try await answer((1 ... 30).map { "@math \"x_{\($0)} = 0\"" }, app)
        XCTAssertEqual(full, "It's on your clipboard.")
        let thirty = pasted
        XCTAssertEqual(thirty?.split(separator: "\n").count, 32)
        let more = try await answer((1 ... 31).map { "@math \"y_{\($0)} = 0\"" }, app)
        XCTAssertEqual(more, "That is more than one board holds, so nothing was copied. Ask for one part at a time.")
        XCTAssertEqual(pasted, thirty)
        XCTAssertTrue(LaTeXNote.rules.contains("even past 12"), "The usual rules stop there")
        await app.shutdown()
    }

    /// A map whose object was lost, or misspelled, is not drawn either.
    func testADiagramThatLostAPartIsNotCopied() async throws {
        let app = try app()
        let objects = ["@obj a 1 1 \"A\"", "@obj b 1 2 \"B\"", "@map a b \"f\""]
        let label = try await answer(objects + ["@map b a \"g\" with bend"], board: "@board diagram \"LaTeX\"", app)
        XCTAssertEqual(label, "One part did not come through, so nothing was copied. Ask once more.")
        let nowhere = try await answer(objects + ["@map b c \"g\""], board: "@board diagram \"LaTeX\"", app)
        XCTAssertEqual(nowhere, "One part did not come through, so nothing was copied. Ask once more.")
        XCTAssertEqual(pasted, Self.before)
        await app.shutdown()
    }

    /// Of two boards, only the last one can be on the clipboard.
    func testAnAnswerWithTwoBoardsSaysWhichOneWasCopied() async throws {
        let app = try app()
        let said = try await answer(["@math \"a = b\"", "@board math \"Part two\"", "@math \"c = d\""], app)
        XCTAssertEqual(said, "The last board is on your clipboard.")
        XCTAssertEqual(pasted, "c = d")
        await app.shutdown()
    }

    /// Cancel strokes, numbers and the like need more than amsmath.
    func testWhatTheCopyCannotShowIsSaid() async throws {
        let app = try app()
        let said = try await answer(["@math \"\\cancel{(x-1)} = b \\tag{1}\""], app)
        XCTAssertEqual(heard.all.suffix(2).joined(separator: " "), "That is all. " + (said ?? ""))
        XCTAssertEqual(said, "It's on your clipboard. The cancel strokes are left out. The equation numbers are left out.")
        XCTAssertEqual(pasted, "{(x - 1)} = b")
        await app.shutdown()
    }

    // MARK: Copies of a board

    /// The person sees what is on the board, so that is copied, but not without a word.
    func testABoardThatLostALineSaysSoWhenItIsCopied() async throws {
        let app = try app()
        open("@board math \"D\"\n@math \"a = b\"\n@math \"= c\" by the lemma\n@math \"= d\"", on: app)
        XCTAssertEqual(app.drawings.boards.first?.lostLines, 1)
        try await ask(app, "Copy that as LaTeX")
        XCTAssertEqual(heard.all.joined(separator: " "), "Copied. One line of it never arrived.")
        XCTAssertEqual(pasted, "\\begin{align*}\n  a &= b \\\\\n  &= d\n\\end{align*}")
        // It stays that way when the board is moved, pinned and added to.
        let board = try XCTUnwrap(app.drawings.boards.first)
        app.drawings.move(board.id, to: CGPoint(x: 40, y: 40))
        app.drawings.togglePin(board.id)
        open("@math \"= e\"", on: app)
        XCTAssertEqual(app.drawings.boards.map(\.lostLines), [1])
        XCTAssertEqual(app.drawings.boards.first?.board.math.lines.count, 3)
        // Drawn again, it is whole. A pinned one would stay as it is, with the new one beside it.
        app.drawings.togglePin(board.id)
        open("@board math \"D\"\n@math \"a = b\"", on: app)
        XCTAssertEqual(app.drawings.boards.map(\.lostLines), [0])
        await app.shutdown()
    }
}
