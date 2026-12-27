import WispCanvas
import XCTest

final class MathBoardModelTests: XCTestCase {
    private func board(_ lines: String...) -> LiveBoard { live(lines.joined(separator: "\n")) }

    func testStacksMathLinesAndNumbersThemForFocus() {
        let board = board(#"@board math "T""#, #"@math "x = y" "given""#, #"@math "x = y""#, "@focus 2")
        XCTAssertEqual(board.math.kind, .math)
        XCTAssertEqual(board.title, "T")
        XCTAssertEqual(board.math.lines, [
            MathBoard.Line(number: 1, latex: "x = y", note: "given"), MathBoard.Line(number: 2, latex: "x = y"),
        ])
        XCTAssertEqual(board.math.lines.map(\.id), ["1", "2"])
        XCTAssertEqual(board.math.focusedID, board.math.lines[1].id)
    }

    /// The highlight is where the voice is, and that is on the new line now.
    func testANewLineTakesTheHighlightAway() {
        let board = board(#"@board math "T""#, #"@math "x""#, "@focus 1", #"@math "y""#)
        XCTAssertNil(board.math.focusedID)
        XCTAssertEqual(self.board("@board diagram", #"@obj a 1 1 "A""#, "@focus a", #"@obj b 1 2 "B""#).math.focusedID, "a")
    }

    func testBuildsADiagram() {
        let board = board(
            #"@board diagram "D""#, #"@obj a 1 1 "A""#, #"@obj b 1 2 "B""#, #"@map a b "f" mono"#, #"@obj c 2 1 "C""#,
            #"@map b c "g""#, "@commute a b c"
        ).math
        XCTAssertEqual(board.objects.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(board.objects[2], MathBoard.Object(id: "c", row: 2, col: 1, latex: "C"))
        XCTAssertEqual(board.maps.first, MathBoard.Map(from: "a", to: "b", latex: "f", kind: .mono, objectsBefore: 2))
        XCTAssertEqual(board.maps.last?.objectsBefore, 3)
        XCTAssertEqual(board.drawableMaps, board.maps)
        XCTAssertEqual(board.drawableFaces, [MathBoard.Face(ids: ["a", "b", "c"])])
    }

    func testSendingAnObjectOrMapAgainUpdatesItInPlace() {
        let board = board(
            #"@obj a 1 1 "A""#, #"@map a b "f""#, #"@obj b 1 2 "B""#, #"@obj a 2 2 "A'""#, #"@map b a "g""#,
            #"@map a b "f" iso left"#, "@commute a b c", "@commute c a b"
        ).math
        XCTAssertEqual(board.objects, [
            MathBoard.Object(id: "a", row: 2, col: 2, latex: "A'"), MathBoard.Object(id: "b", row: 1, col: 2, latex: "B"),
        ])
        XCTAssertEqual(board.maps.map(\.kind), [.iso, .plain])
        XCTAssertEqual(board.maps[0].objectsBefore, 1, "it arrived when there was one")
        XCTAssertEqual(board.faces.count, 1)
    }

    /// Two maps between the same objects are both kept, even when the bend was forgotten.
    func testKeepsParallelMaps() {
        XCTAssertEqual(board(#"@map a b "f""#, #"@map a b "g""#).math.maps.map(\.latex), ["f", "g"])
        XCTAssertEqual(board("@map a b bend 1", "@map a b bend -1").math.maps.map(\.bend), [1, -1])
    }

    func testHoldsBackMapsAndFacesUntilTheirObjectsArrive() {
        let early = board(#"@obj a 1 1 "A""#, #"@map a b "f""#, "@map a a", "@commute a b c")
        XCTAssertEqual(early.math.drawableMaps.map(\.id.to), ["a"])
        XCTAssertEqual(early.math.drawableFaces, [])
        let late = maths([#"@obj b 1 2 "B""#, #"@obj c 2 2 "C""#]).reduce(early) { $0.applying($1) }
        XCTAssertEqual(late.math.drawableMaps.count, 2)
        XCTAssertEqual(late.math.drawableFaces.count, 1)
    }

    func testMathCountsAsContentAndANewBoardDropsIt() {
        XCTAssertTrue(LiveBoard().isEmpty)
        XCTAssertFalse(board(#"@math "x""#).isEmpty)
        XCTAssertFalse(board(#"@obj a 1 1 "A""#).isEmpty)
        let full = [#"@math "x""#, #"@obj a 1 1 "A""#, "@map a a", #"@node n "N""#].joined(separator: "\n")
        XCTAssertEqual(live(full + "\n@board math"), LiveBoard(math: MathBoard(kind: .math)))
        XCTAssertEqual(live(full + "\n@board flow \"F\""), LiveBoard(ink: Board(kind: .flow, title: "F")))
        XCTAssertEqual(live(full + "\n@clear"), LiveBoard())
    }

    func testAgreesWithTheParserAboutMathLimits() {
        let commands = maths((0..<90).flatMap {
            [#"@math "x_\#($0)""#, #"@obj o\#($0) 1 1 "X""#, #"@map a b "f_\#($0)""#, "@commute a b c\($0)"]
        })
        let board = commands.reduce(MathBoard()) { board, command in
            let next = board.applying(command)
            XCTAssertNotEqual(next, board, "\(command)")
            return next
        }
        XCTAssertEqual(board.lines.count + board.objects.count + board.maps.count + board.faces.count, commands.count)
        XCTAssertEqual(board.applying(.math(latex: "one more")), board)
    }

    /// Commands can also be made by hand, so the board holds them to the limits itself.
    func testOddCommandsAreHeldToTheLimits() {
        let many = (0 ..< 500).reduce(MathBoard()) { board, index in
            board.applying(.obj(id: "\(index)", row: .max - index, col: .min + index, latex: "x"))
                .applying(.map(from: "0", to: "0", latex: "\(index)", bend: .max))
                .applying(.commute(ids: ["a", "b", "\(index)"]))
        }
        XCTAssertEqual([many.objects.count, many.maps.count, many.faces.count], [MathLimits.objects, MathLimits.maps, MathLimits.faces])
        XCTAssertTrue(many.objects.allSatisfy { $0.row == MathLimits.grid && $0.col == 0 })
        XCTAssertTrue(many.maps.allSatisfy { $0.bend == MathLimits.bend })
    }

    func testApplyingLeavesTheOriginalAlone() {
        let before = live("@obj a 1 1 \"A\"")
        let after = before.applying(.obj(id: "e", row: 2, col: 0, latex: "E"))
        XCTAssertEqual(before.math.objects.count, 1)
        XCTAssertEqual(after.math.objects.count, 2)
    }

    // MARK: As text

    func testABoardAsTextMakesTheSameBoardAgain() {
        let streams = [
            "@board math \"Why $\\ker T$ is \\\"small\\\"\"\n@math \"\\begin{pmatrix} 1 & 2 \\\\ 0 & 1 \\end{pmatrix} v = w\" \"since $v \\ne 0$\"\n@math \"= 0\"\n@focus 2",
            DiagramFixture.kinds.stream, DiagramFixture.snake.stream, DiagramFixture.triangle.stream + "\n@focus h", DiagramFixture.parallel.stream,
        ]
        for stream in streams {
            let board = live(stream).math
            XCTAssertFalse(board.lines.isEmpty && board.objects.isEmpty)
            let again = live(board.drawLines.joined(separator: "\n")).math
            // When a map arrived is not part of the text.
            XCTAssertEqual(again.drawLines, board.drawLines)
            XCTAssertEqual(again.lines, board.lines)
            XCTAssertEqual(again.objects, board.objects)
            XCTAssertEqual(again.maps.map(\.id), board.maps.map(\.id))
            XCTAssertEqual(again.focusedID, board.focusedID)
        }
    }

    func testAnyTextComesBackFromBetweenItsQuotes() {
        for text in ["a \"b\" c", "\\frac{1}{2}", "x \\\\", "", "$x$ and \"y\""] {
            let board = live("@board flow \"t\"\n@node a \(ReplySplitter.quoted(text + "."))").ink
            XCTAssertEqual(board.nodes.first?.text, text + ".")
        }
        XCTAssertEqual(ReplySplitter.quoted("a\\"), "\"a\"")
        XCTAssertEqual(ReplySplitter.quoted("\\\"a"), "\"\\\"a\"", "a backslash before a quote cannot be written")
    }

    func testNamesAreReadAloud() {
        XCTAssertEqual(live(DiagramFixture.triangle.stream).math.spokenNames, ["Kill the kernel first", "G", "H", "G/K", "φ", "π", "φ\u{304}"])
    }
}
