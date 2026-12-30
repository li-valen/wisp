import CoreGraphics
import XCTest
@testable import WispCanvas

/// Numbers, names and axes of charts, and the line under a title.
final class ChartTests: XCTestCase {
    private let wide = CGSize(width: 860, height: 460)

    // MARK: Numbers

    func testAllNumbersOfASeriesHaveAsManyDecimals() {
        XCTAssertEqual(ChartNumber.series([12, 9.9, 9, 8.7]), ["12.0", "9.9", "9.0", "8.7"])
        XCTAssertEqual(ChartNumber.series([1240, -310.25, 0]), ["1,240.00", "-310.25", "0.00"])
        XCTAssertEqual(ChartNumber.series([40, 20, -10]), ["40", "20", "-10"])
        XCTAssertEqual(ChartNumber.series([2_400_000, 3_000_000, 950]), ["2.4M", "3.0M", "950"])
        XCTAssertEqual(ChartNumber.series([]), [])
        // Very small numbers keep their own digits.
        XCTAssertEqual(ChartNumber.series([0.004, 1]), ["0.004", "1"])
    }

    func testDigitsAreAllAsWideAndAValueFitsItsRoom() {
        func width(_ text: String, _ type: InkType) -> CGFloat { InkText(text, type: type, width: .greatestFiniteMagnitude).size.width }
        for type in [InkType.figure, .loudFigure] {
            XCTAssertEqual(width("1111", type), width("8080", type), accuracy: 1)
        }
        let bars = [111.1, 88.8, -47.25].enumerated().map { Board.Bar(label: "Row \($0)", value: $1) }
        for bar in BoardLayout.layout(Board(kind: .chart, bars: bars), in: wide).bars {
            XCTAssertLessThanOrEqual(width(bar.valueLabel.text, .loudFigure), bar.valueLabel.frame.width + 1, bar.valueLabel.text)
        }
    }

    func testANameHasRoomToBecomeBold() {
        let names = ["Finland", "Netherlands", "Bosnia and Herzegovina", "Saint Vincent and the Grenadines", "WWW", "Illinois"]
        let board = Board(kind: .chart, bars: names.map { .init(label: $0, value: 3) })
        let laidOut = BoardLayout.layout(board, in: CGSize(width: 420, height: 460))
        for bar in laidOut.bars {
            // Text is set at its normal size, and the drawing of it is scaled.
            let size = CGSize(width: bar.label.frame.width / laidOut.scale, height: bar.label.frame.height / laidOut.scale)
            let (quiet, loud) = (InkText(bar.label.text, type: .node(.note), width: size.width), InkText(bar.label.text, type: .loudName, width: size.width))
            XCTAssertLessThanOrEqual(loud.size.height, quiet.size.height, bar.label.text)
        }
    }

    func testLongNamesNeverRunIntoEachOther() {
        let names = ["Not enough pay for the work they do every day", "No opportunities for advancement or for learning new things", "Feeling disrespected at work"]
        for count in [3, 12] {
            let bars = (0 ..< count).map { Board.Bar(label: names[$0 % 3] + " \($0)", value: 3) }
            let laidOut = BoardLayout.layout(Board(kind: .chart, title: "Why people leave", bars: bars), in: CGSize(width: 680, height: 560))
            for (first, second) in zip(laidOut.bars, laidOut.bars.dropFirst()) {
                XCTAssertLessThanOrEqual(first.label.frame.maxY, second.label.frame.minY, first.label.text)
            }
            XCTAssertLessThanOrEqual(laidOut.bars.last?.label.frame.maxY ?? .infinity, 560)
        }
    }

    func testYearsOnAnAxisHaveNoComma() throws {
        let board = Board(kind: .chart, dots: [2010.0, 2017, 2023].map { .init(label: "", x: $0, y: $0 * 20) })
        let plot = try XCTUnwrap(BoardLayout.layout(board, in: wide).plot)
        XCTAssertTrue(plot.xTicks.map(\.label.text).contains("2010"), "\(plot.xTicks.map(\.label.text))")
        XCTAssertTrue(plot.yTicks.allSatisfy { $0.label.text.contains(",") })
    }

    // MARK: Axes

    private let laptops = Board(kind: .chart, title: "Laptops", dots: [.init(label: "Air", x: 1.24, y: 1099), .init(label: "Pro", x: 2.14, y: 2499)])

    func testAxesAreNamedAtTheirEnds() throws {
        let named = laptops.applying(.axis(x: "Weight, kg", y: "Price, $"))
        for size in [wide, CGSize(width: 380, height: 640)] {
            let board = BoardLayout.layout(named, in: size)
            let plot = try XCTUnwrap(board.plot)
            let (x, y) = (try XCTUnwrap(plot.xName), try XCTUnwrap(plot.yName))
            XCTAssertEqual([x.text, y.text], ["Weight, kg", "Price, $"])
            XCTAssertGreaterThanOrEqual(x.frame.minY, plot.xTicks.map(\.label.frame.maxY).max() ?? 0)
            XCTAssertGreaterThan(x.frame.maxX, plot.frame.maxX - 1)
            XCTAssertLessThanOrEqual(y.frame.maxY, plot.yTicks.map(\.label.frame.minY).min() ?? 0)
            XCTAssertTrue(CGRect(origin: .zero, size: size).contains(x.frame.union(y.frame)))
            XCTAssertEqual(board.strays + board.coveredLabels, [])
            XCTAssertTrue(board.spokenSummary.contains("Across: Weight, kg. Up: Price, $"))
        }
    }

    func testAnAxisWithoutANameTakesNoRoom() throws {
        let plain = try XCTUnwrap(BoardLayout.layout(laptops, in: wide).plot)
        XCTAssertNil(plain.xName)
        XCTAssertNil(plain.yName)
        let half = try XCTUnwrap(BoardLayout.layout(laptops.applying(.axis(x: "", y: "Price, $")), in: wide).plot)
        XCTAssertNil(half.xName)
        XCTAssertEqual(half.frame.maxY, plain.frame.maxY, accuracy: 0.01)
        XCTAssertGreaterThan(half.frame.minY, plain.frame.minY)
    }

    // MARK: Title

    func testTheUnderlineEndsWithAWordAndClearOfTheLetters() throws {
        for (title, word) in [("How a web request works", "How"), ("Coffee per person", "Coffee"), ("A binary search tree", "A binary"), ("Sales", "Sales")] {
            let board = BoardLayout.layout(Board(.flow, "a>b", title: title), in: wide)
            let element = try XCTUnwrap(board.elements(.light).first { $0.key == .title })
            guard case let .stroke(swash, path, _, _)? = element.parts.last else { return XCTFail("no underline") }
            let width = InkText(word, type: .title, width: .greatestFiniteMagnitude).size.width
            XCTAssertEqual(try XCTUnwrap(swash.points.last).x, element.frame.minX + width, accuracy: 1, title)
            // The lowest any letter reaches, by the font's own measure.
            let font = InkType.title.font
            let height = InkText(title, type: .title, width: 800).size.height
            let descender = element.frame.minY + (height + CTFontGetAscent(font) + CTFontGetDescent(font)) / 2
            XCTAssertGreaterThanOrEqual(path.boundingBoxOfPath.minY, descender + 2, title)
        }
    }
}
