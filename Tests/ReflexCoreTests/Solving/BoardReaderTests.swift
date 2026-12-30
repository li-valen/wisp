import LiveWatchCore
import XCTest
@testable import ReflexCore

/// What a drawn board is read as, and how far things are from each other.
final class BoardReaderTests: XCTestCase {
    private let area = PixelRect(x: 0, y: 0, width: 900, height: 900)

    private struct Reader: PictureReading {
        var texts: [String?] = []
        func lines(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords] { [] }
        func numbers(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords] { [] }
        func cells(_ picture: ColorPicture, _ boxes: [PixelRect]) -> [String?] { boxes.map { _ in nil } }
    }

    private func grid(_ style: BoardStyle, off: (x: Double, y: Double) = (0, 0), _ rows: Int = 8, _ columns: Int = 8) throws -> BoardGrid {
        let (one, two) = (style.box(0, 0, rows, columns), style.box(rows - 1, columns - 1, rows, columns)), turned = style.isTurned
        let (first, last) = turned ? (two, one) : (one, two)
        return try XCTUnwrap(BoardGrid(from: (first.midX + off.x, first.midY + off.y), to: (last.midX - off.x, last.midY + off.y), rows: rows, columns: columns, isTurned: turned))
    }

    private let start = BoardState.cells(["rnbqkbnr", "pppppppp", "........", "........", "........", "........", "PPPPPPPP", "RNBQKBNR"])!

    func testFindsTheCellsAlthoughClaudeIsSomePixelsOff() throws {
        for style in BoardStyle.chess {
            let picture = BoardPainter.picture(start, style, area: area, at: 0, serial: 1)
            for off in [(0.0, 0.0), (6, -5), (-7, 8), (9, 3)] {
                let found = try grid(style, off: off).snapped(to: picture)
                for (row, column) in [(0, 0), (4, 3), (7, 7), (0, 7)] {
                    let box = found.box(BoardCell(row: row, column: column)), real = style.box(row, column, 8, 8)
                    XCTAssertLessThanOrEqual(max(abs(Double(box.x) - real.minX), abs(Double(box.y) - real.minY)), 1, "\(style.cell) \(off) \(row) \(column): \(box) \(real)")
                }
            }
        }
    }

    /// Every piece on every ground, in every set, also with a mark under it that was not there when the book was made.
    func testAPieceIsTheSameOnEveryGround() throws {
        for (index, style) in BoardStyle.chess.enumerated() {
            let picture = BoardPainter.picture(start, style, area: area, at: 0, serial: 1), grid = try grid(style, off: (3, -4)).snapped(to: picture)
            let learned = try BoardReader.learned(picture, grid, see: start, paint: BoardPaint(), reader: Reader())
            XCTAssertEqual(learned.corrected, [], "set \(index)")
            XCTAssertFalse(learned.reader.book.groundCounts, "set \(index)")
            #if DEBUG
            let rounds = 3
            #else
            let rounds = 40
            #endif
            var dice = Dice(UInt64(index) + 9), wrong: [String: Int] = [:], unsure = 0
            for round in 0..<rounds {
                let cells = (0..<8).map { _ in (0..<8).map { _ in dice.roll(2) == 0 ? "." : String(Array("pnbrqkPNBRQK")[dice.roll(12)]) } }
                let marked: Set<BoardCell> = [BoardCell(row: round % 8, column: dice.roll(8)), BoardCell(row: dice.roll(8), column: round % 8)]
                let seen = learned.reader.cells(BoardPainter.picture(cells, style, marked: marked, area: area, at: 0, serial: 2))
                for (cell, name) in zip(seen, cells.joined()) {
                    if cell.name != name { wrong["\(name) as \(cell.name ?? "?")", default: 0] += 1 }
                    if !cell.isSure { unsure += 1 }
                }
            }
            XCTAssertEqual(wrong, [:], "set \(index), gap \(learned.reader.book.gap)")
            XCTAssertLessThan(unsure, 30, "set \(index), gap \(learned.reader.book.gap)")
        }
    }

    func testThingsHalfwayAreNoLegalBoard() throws {
        let style = BoardStyle.chess[0], picture = BoardPainter.picture(start, style, area: area, at: 0, serial: 1)
        let reader = try BoardReader.learned(picture, try grid(style).snapped(to: picture), see: start, paint: BoardPaint(), reader: Reader()).reader
        let move = BoardPainter.Moving(name: "P", from: style.box(6, 4, 8, 8), to: style.box(4, 4, 8, 8), share: 0.25)
        var next = start
        (next[6][4], next[4][4]) = (".", "P")
        let halfway = BoardPainter.picture(next, style, moving: [move], hidden: [BoardCell(row: 4, column: 4)], area: area, at: 0, serial: 2), seen = reader.cells(halfway)
        XCTAssertFalse(seen.allSatisfy(\.isSure) && seen.map(\.name) == next.joined().map { $0 }, "it is not there yet")
    }

    func testSomethingNewIsNotTheOnlyThingThatIsKnown() throws {
        let covers = PixelColor(red: 168, green: 198, blue: 108), style = BoardStyle(cell: 60, light: PixelColor(red: 217, green: 217, blue: 217), dark: PixelColor(red: 217, green: 217, blue: 217), things: .letters, last: nil, grounds: ["#": covers])
        let before = [[String]](repeating: ["#", "#", "#"], count: 3), picture = BoardPainter.picture(before, style, area: area, at: 0, serial: 1), grid = try grid(style, 3, 3).snapped(to: picture)
        let reader = try BoardReader.learned(picture, grid, see: before, paint: BoardPaint(), reader: Reader()).reader
        let seen = reader.cells(BoardPainter.picture([["#", ".", "3"], ["#", "#", "#"], ["#", "#", "#"]], style, area: area, at: 0, serial: 2))
        XCTAssertEqual(reader.doubt(seen[0], is: "#"), 0)
        XCTAssertGreaterThan(reader.doubt(seen[1], is: "#"), 0.3)
        XCTAssertGreaterThan(reader.doubt(seen[2], is: "#"), 0.3)
    }

    func testAWhiteLetterOnGrayIsNoEmptyWhiteCell() throws {
        let gray = PixelColor(red: 136, green: 136, blue: 136)
        let page = BoardStyle(cell: 60, light: .white, dark: .white, things: .letters, last: nil), tiles = BoardStyle(cell: 60, light: gray, dark: gray, things: .letters, last: nil)
        let empty = CellLook(BoardPainter.picture([[".", "."]], page, area: area, at: 0, serial: 1), PixelRect(x: 60, y: 40, width: 60, height: 60))
        let letter = CellLook(BoardPainter.picture([["A", "."]], tiles, area: area, at: 0, serial: 2), PixelRect(x: 60, y: 40, width: 60, height: 60))
        XCTAssertGreaterThan(letter.difference(to: empty), 0.5)
        XCTAssertGreaterThan(empty.difference(to: letter), 0.5)
    }

    func testColorsThatMeanSomething() throws {
        let style = BoardStyle(cell: 70, things: .letters, last: nil, grounds: ["A": PixelColor(red: 106, green: 170, blue: 100), "B": PixelColor(red: 201, green: 180, blue: 88), "C": PixelColor(red: 120, green: 124, blue: 126)])
        let picture = BoardPainter.picture([["A", "B", "C"], ["C", "A", "B"]], style, area: area, at: 0, serial: 1), grid = try grid(style, 2, 3).snapped(to: picture)
        let paint = BoardPaint(["g": try XCTUnwrap(BoardPaint.shade("#6aaa64")), "y": try XCTUnwrap(BoardPaint.shade("#c9b458")), "x": try XCTUnwrap(BoardPaint.shade("gray"))])
        let learned = try BoardReader.learned(picture, grid, see: [["Ag", "By", "Cx"], ["Cx", "Ag", "By"]], paint: paint, reader: Reader())
        XCTAssertEqual(learned.cells, [["Ag", "By", "Cx"], ["Cx", "Ag", "By"]])
        let other = BoardStyle(cell: 70, things: .letters, last: nil, grounds: ["A": PixelColor(red: 120, green: 124, blue: 126)])
        let seen = learned.reader.cells(BoardPainter.picture([["A", "A", "A"], ["A", "A", "A"]], other, area: area, at: 0, serial: 2))
        XCTAssertEqual(seen.first?.name, "Ax", "the same letter with another color behind it")
    }
}
