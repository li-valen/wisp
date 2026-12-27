import XCTest
@testable import WispCanvas

/// Where the lines of a board of text are: all of them, in order, on the paper and in type that can be read.
final class TextLayoutTests: XCTestCase {
    /// The room on a 14 inch MacBook.
    private let usual = CGSize(width: 680, height: 560), most = CGSize(width: 1464, height: 797)

    private func text(_ stream: String, _ usual: CGSize? = nil, upTo most: CGSize? = nil) throws -> LaidOutText {
        guard case let .text(text) = SheetLayout.layout(live(stream), preferring: usual ?? self.usual, upTo: most ?? self.most) else {
            // Never a skip: the run would stay green, and nothing here would have been looked at.
            XCTFail("not laid out as text")
            throw CancellationError()
        }
        return text.growing()
    }

    private static let wild = [
        "@board text \"Alles auf einmal\"", "@text \"\(String(repeating: "A long sentence that goes on ", count: 14))\"",
        "@text \"请在星期五十点来，我会带上所有的文件，还有咖啡。\"", "@text \"- 🎉 party 👩‍👩‍👧 with $\\frac{\\frac{a}{b}}{c}$\"", "@text \"2. שלום وداعا\"",
        "@code \"\(String(repeating: "abcdefghij", count: 40))\"", "@code \"            \(String(repeating: "x", count: 90))\"", "@code \"\"", "@code \"end\"",
        "@text \"$\(String(repeating: "x + ", count: 60))y$\"", "@text \"## \(String(repeating: "Heading ", count: 20))\"",
    ].joined(separator: "\n")

    private func check(_ text: LaidOutText, _ count: Int, _ name: String) {
        XCTAssertEqual(text.rows.count, count, name)
        let sheet = CGRect(origin: .zero, size: text.size)
        for (above, below) in zip(text.rows, text.rows.dropFirst()) { XCTAssertLessThanOrEqual(above.frame.maxY, below.frame.minY + 0.01, name) }
        for row in text.rows {
            for words in row.words { XCTAssertTrue(sheet.insetBy(dx: 15, dy: 15).contains(words.frame), "\(name): \(row.id) at \(words.frame) of \(sheet)") }
        }
        for card in text.cards { XCTAssertTrue(sheet.insetBy(dx: 15, dy: 15).contains(card.frame), name) }
    }

    func testEverythingIsOnThePaper() throws {
        try check(text(Self.wild), 10, "wild")
        try check(text(TextStreamTests.stream), 9, "usual")
        let forty = "@board text \"Forty\"\n" + (1 ... 40).map { "@text \"\($0). Step number \($0)\"" }.joined(separator: "\n")
        let long = try text(forty)
        check(long, 40, "forty")
        XCTAssertTrue(long.isReadable)
        XCTAssertLessThanOrEqual(long.size.height, most.height)
    }

    func testTypeOnlyGetsSmallerWhenThereIsNoRoom() throws {
        func size(_ count: Int) throws -> CGFloat { try text("@board text \"Steps\"\n" + (1 ... count).map { "@text \"- Step \($0)\"" }.joined(separator: "\n")).em }
        XCTAssertEqual(try size(1), 16)
        XCTAssertEqual(try size(20), 16)
        let sizes = try [30, 35, 40, 60].map(size)
        XCTAssertEqual(sizes, sizes.sorted(by: >))
        XCTAssertGreaterThanOrEqual(sizes[2], 11)
        XCTAssertLessThan(sizes[3], 11, "too much for one board, and still nothing is left out")
    }

    /// On a display that is much smaller than the one it was written on.
    func testNothingIsLeftOutHoweverSmallTheRoomIs() throws {
        let small = try text(Self.wild, CGSize(width: 400, height: 300), upTo: CGSize(width: 420, height: 300))
        XCTAssertEqual(small.rows.count, 10)
        XCTAssertFalse(small.isReadable)
        XCTAssertLessThanOrEqual(small.size.height, 300)
        for size in [CGSize.zero, CGSize(width: 2, height: 900)] { _ = SheetLayout.layout(live(Self.wild), in: size) }
    }

    func testPaperWithTextIsNeverWide() throws {
        let wide = CGSize(width: 900, height: 560)
        XCTAssertLessThanOrEqual(try text(Self.wild, wide, upTo: CGSize(width: 2400, height: 1300)).size.width, TextPageLayout.widest)
    }

    // MARK: Lines

    func testALineOfCodeKeepsItsIndentAndGoesOnFurtherIn() throws {
        let code = try text("@code \"    a\"\n@code \"b\"\n@code \"\(String(repeating: "word ", count: 40))\"\n@code \"        \(String(repeating: "y", count: 80))\"")
        XCTAssertGreaterThan(code.rows[0].words[0].frame.width, code.rows[1].words[0].frame.width * 4, "the blanks have their width")
        XCTAssertEqual(code.rows[2].words.count, 2)
        XCTAssertGreaterThan(code.rows[2].words[1].corner.x, code.rows[2].words[0].corner.x)
        XCTAssertEqual(code.rows[3].words.count, 2)
        XCTAssertGreaterThan(code.rows[3].words[0].frame.width, 300, "no row of blanks alone")
        XCTAssertEqual(code.cards.count, 1)
        XCTAssertEqual(code.cards[0].frame.width, try text("@code \"a\"").cards[0].frame.width, "a card never gets wider")
    }

    func testEveryRunOfCodeHasACardOfItsOwn() throws {
        let cards = try text("@code \"a\"\n@code \"b\"\n@text \"and\"\n@code \"c\"").cards
        XCTAssertEqual(cards.map(\.id), ["1", "4"])
        XCTAssertLessThan(cards[0].frame.maxY, cards[1].frame.minY)
    }

    func testStepsAndPointsStandUnderEachOther() throws {
        let list = try text("@text \"1. One\"\n@text \"10. Ten\"\n@text \"- Point\"")
        XCTAssertEqual(Set(list.rows.map { $0.words[0].corner.x }).count, 1)
        for row in list.rows.prefix(2) {
            let sign = try XCTUnwrap(row.sign)
            XCTAssertLessThan(sign.frame.maxX, row.words[0].frame.minX)
            XCTAssertEqual(sign.frame.midY, row.words[0].frame.midY, accuracy: 1)
        }
        XCTAssertNotNil(list.rows[2].dot)
    }

    // MARK: While it fills

    func testLinesStayWhereTheyAreWhileMoreCome() throws {
        let lines = TextStreamTests.stream.components(separatedBy: "\n")
        var before: [CGRect] = []
        for count in 2 ... lines.count {
            let rows = try text(lines.prefix(count).joined(separator: "\n")).rows.map(\.frame)
            XCTAssertEqual(Array(rows.prefix(before.count)), before, "after \(lines[count - 1])")
            before = rows
        }
    }

    func testMoreGoesUnderATextThatSomebodyReads() throws {
        let old = SheetLayout.layout(live("@board text \"T\"\n@text \"a\""), preferring: usual, upTo: most).growing()
        let longer = live("@board text \"T\"\n@text \"a\"\n@text \"- b\"")
        let fresh = SheetLayout.layout(longer, preferring: usual, upTo: most).growing()
        XCTAssertEqual(old.continued(with: longer, as: fresh, upTo: most), fresh)
        let other = live("@board text \"T\"\n@text \"## a\"")
        XCTAssertNil(old.continued(with: other, as: SheetLayout.layout(other, preferring: usual, upTo: most).growing(), upTo: most))
    }

    // MARK: What a circle finds

    func testEveryLineIsAPartWithItsNumber() throws {
        let parts = SheetLayout.layout(live(TextStreamTests.stream), in: most).parts
        XCTAssertEqual(parts.map(\.id), ["1", "2", "3", "4", "5", "7", "8", "9"], "an empty line of code is nothing")
        XCTAssertEqual(parts.first { $0.id == "2" }?.text, "Open **Terminal**")
        for part in parts { XCTAssertTrue(part.middles.allSatisfy(part.frame.insetBy(dx: -1, dy: -1).contains), part.id) }
    }

    func testIsReadAloudWithoutItsMarks() {
        let spoken = SheetLayout.layout(live(TextStreamTests.stream), in: most).spokenSummary
        XCTAssertTrue(spoken.hasPrefix("Run the tests. Once. Open Terminal. Go to your project."), spoken)
        XCTAssertFalse(spoken.contains("*"))
    }

    // MARK: Speed

    /// A board is laid out for each line that arrives, on the main thread. What was set before is not set again.
    func testAnotherLineTakesNoTime() async throws {
        await SheetLayout.warmUp()
        let lines = ["@board text \"Speed\""] + (1 ... 60).map { "@text \"\($0). Step number \($0), with a few words more to break\"" }
        let boards = (2 ... lines.count).map { live(lines.prefix($0).joined(separator: "\n")) }
        let time = ContinuousClock().measure { for board in boards { _ = SheetLayout.layout(board, preferring: usual, upTo: most).growing() } }
        print("A line on a board of text takes \(time / boards.count)")
        XCTAssertLessThan(time / boards.count, .milliseconds(8), "in a debug build")
    }
}
