import WispCanvas
import XCTest

final class MathBoardTests: XCTestCase {
    private func board(_ lines: String...) -> Board {
        draws(lines).reduce(Board()) { $0.applying($1) }
    }

    func testStacksMathLinesAndNumbersThemForFocus() {
        let board = board(#"@board math "T""#, #"@math "x = y" "given""#, #"@math "x = y""#, "@focus 2")
        XCTAssertEqual(board.kind, .math)
        XCTAssertEqual(board.lines, [
            Board.MathLine(number: 1, latex: "x = y", note: "given"), Board.MathLine(number: 2, latex: "x = y"),
        ])
        XCTAssertEqual(board.lines.map(\.id), ["1", "2"])
        XCTAssertEqual(board.focusedID, board.lines[1].id)
    }

    func testBuildsADiagram() {
        let board = board(
            #"@board diagram "D""#, #"@obj a 1 1 "A""#, #"@obj b 1 2 "B""#, #"@obj c 2 1 "C""#,
            #"@map a b "f" mono"#, #"@map b c "g""#, "@commute a b c"
        )
        XCTAssertEqual(board.objects.map(\.id), ["a", "b", "c"])
        XCTAssertEqual(board.objects[2], Board.Object(id: "c", row: 2, col: 1, latex: "C"))
        XCTAssertEqual(board.maps.first, Board.Map(from: "a", to: "b", latex: "f", kind: .mono))
        XCTAssertEqual(board.drawableMaps, board.maps)
        XCTAssertEqual(board.drawableFaces, [Board.Face(ids: ["a", "b", "c"])])
    }

    func testSendingAnObjectOrMapAgainUpdatesItInPlace() {
        let board = board(
            #"@obj a 1 1 "A""#, #"@obj b 1 2 "B""#, #"@obj a 2 2 "A'""#, #"@map a b "f""#, #"@map b a "g""#,
            #"@map a b "f" iso left"#, "@commute a b c", "@commute c a b"
        )
        XCTAssertEqual(board.objects, [
            Board.Object(id: "a", row: 2, col: 2, latex: "A'"), Board.Object(id: "b", row: 1, col: 2, latex: "B"),
        ])
        XCTAssertEqual(board.maps.map(\.kind), [.iso, .plain])
        XCTAssertEqual(board.faces.count, 1)
    }

    /// Two maps between the same objects are both kept, even when the bend was forgotten.
    func testKeepsParallelMaps() {
        XCTAssertEqual(board(#"@map a b "f""#, #"@map a b "g""#).maps.map(\.latex), ["f", "g"])
        XCTAssertEqual(board("@map a b bend 1", "@map a b bend -1").maps.map(\.bend), [1, -1])
    }

    func testHoldsBackMapsAndFacesUntilTheirObjectsArrive() {
        let early = board(#"@obj a 1 1 "A""#, #"@map a b "f""#, "@map a a", "@commute a b c")
        XCTAssertEqual(early.drawableMaps, [Board.Map(from: "a", to: "a")])
        XCTAssertEqual(early.drawableFaces, [])
        let late = draws([#"@obj b 1 2 "B""#, #"@obj c 2 2 "C""#]).reduce(early) { $0.applying($1) }
        XCTAssertEqual(late.drawableMaps.count, 2)
        XCTAssertEqual(late.drawableFaces.count, 1)
    }

    func testMathCountsAsContentAndANewBoardDropsIt() {
        XCTAssertTrue(Board().isEmpty)
        XCTAssertFalse(board(#"@math "x""#).isEmpty)
        XCTAssertFalse(board(#"@obj a 1 1 "A""#).isEmpty)
        XCTAssertEqual(board(#"@math "x""#, #"@obj a 1 1 "A""#, "@map a a", "@board math"), Board(kind: .math))
    }

    func testAgreesWithTheParserAboutMathLimits() {
        let lines = (0..<90).flatMap {
            [#"@math "x_\#($0)""#, #"@obj o\#($0) 1 1 "X""#, #"@map a b "f_\#($0)""#, "@commute a b c\($0)"]
        }
        let commands = draws(lines)
        let board = commands.reduce(Board()) { board, command in
            let next = board.applying(command)
            XCTAssertNotEqual(next, board, "\(command)")
            return next
        }
        XCTAssertEqual(board.lines.count + board.objects.count + board.maps.count + board.faces.count, commands.count)
        let more = DrawCommand.math(latex: "one more")
        XCTAssertEqual(board.applying(more), board)
    }
}
