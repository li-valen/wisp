import CoreText
import XCTest
@testable import Wisp

/// How words are broken into lines for a slip. A slip has four lines at most, and nothing on it is ever cut off.
@MainActor
final class SlipTextTests: XCTestCase {
    static let long = """
    The kernel is the set of all vectors that the map sends to zero, and its dimension tells you how many directions are lost on the way, \
    which is why it is called the nullity
    """
    private static let chinese = String(repeating: "核是线性映射送到零的所有向量的集合，", count: 9)
    private static let address = "https://example.com/" + String(repeating: "a-very-long-path/", count: 12)

    private func words(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }
    private func words(_ slips: [SlipText]) -> [String] { slips.flatMap(\.lines).flatMap { words($0) }.filter { $0 != "…" } }

    func testAShortSentenceIsOneSlipWithOneLine() throws {
        let slips = SlipText.pieces(of: "Click Save.")
        XCTAssertEqual(slips.map(\.lines), [["Click Save."]])
        let one = try XCTUnwrap(slips.first)
        XCTAssertLessThan(one.size.width, 110)
        XCTAssertLessThan(one.size.height, 30)
    }

    func testALongSentenceBecomesSeveralSlipsOfFourLinesAtMost() {
        for sentence in [Self.long + ".", Self.chinese, Self.address, "See " + Self.address + " for more.", String(repeating: "🙂", count: 200)] {
            let slips = SlipText.pieces(of: sentence)
            XCTAssertGreaterThan(slips.count, 1, sentence)
            for slip in slips {
                XCTAssertTrue((1...CompanionMetrics.bubbleMaxLines).contains(slip.lines.count), "\(slip.lines)")
                XCTAssertLessThanOrEqual(slip.size.width, CompanionMetrics.bubbleMaxWidth, "\(slip.lines)")
                XCTAssertFalse(slip.lines.contains { $0.trimmingCharacters(in: .whitespaces).isEmpty }, "\(slip.lines)")
            }
        }
    }

    /// The voice adds a comma where it takes a breath. On paper that would be a mistake.
    func testNotOneWordOrCommaIsAddedOrLost() {
        XCTAssertEqual(words(SlipText.pieces(of: Self.long + ".")), words(Self.long + "."))
        XCTAssertEqual(SlipText.pieces(of: Self.chinese).flatMap(\.lines).joined(), Self.chinese)
        XCTAssertEqual(SlipText.pieces(of: Self.address).flatMap(\.lines).joined(), Self.address)
    }

    /// Whoever reads the first part knows that more comes.
    func testAPartThatIsNoEndSaysSo() throws {
        let slips = SlipText.pieces(of: Self.long.replacingOccurrences(of: ",", with: "") + ".")
        XCTAssertGreaterThan(slips.count, 1)
        for slip in slips.dropLast() { XCTAssertTrue(try XCTUnwrap(slip.lines.last).hasSuffix(" …"), "\(slip.lines)") }
        XCTAssertTrue(try XCTUnwrap(slips.last?.lines.last).hasSuffix("nullity."))
    }

    func testNoLineHoldsASingleWordIfTheOthersCanShareIt() throws {
        for sentence in ["Open the File menu at the very top of the window, then choose Export it.", "It is the small gear in the lower left corner, right below your own name."] {
            let lines = try XCTUnwrap(SlipText.pieces(of: sentence).first).lines
            XCTAssertGreaterThan(lines.count, 1)
            XCTAssertGreaterThan(words(try XCTUnwrap(lines.last)).count, 1, "\(lines)")
        }
    }

    func testBlanksAndEmptyTextAreNoSlip() {
        for text in ["", "   ", "\n"] { XCTAssertEqual(SlipText.pieces(of: text), []) }
        XCTAssertNil(SlipText.question("  "))
    }

    /// The person's own words are one slip, however many there are: they only stand there until the answer begins.
    func testAQuestionIsOneSlipInQuotes() throws {
        XCTAssertEqual(try XCTUnwrap(SlipText.question("Where is Save")).lines, ["“Where is Save”"])
        for text in [Self.long, Self.chinese, Self.address] {
            let slip = try XCTUnwrap(SlipText.question(text))
            XCTAssertEqual(slip.lines.count, CompanionMetrics.bubbleMaxLines)
            XCTAssertTrue(try XCTUnwrap(slip.lines.last).hasSuffix("…”"), "\(slip.lines)")
            XCTAssertLessThanOrEqual(slip.size.width, CompanionMetrics.bubbleMaxWidth)
        }
        let last = try XCTUnwrap(SlipText.question(Self.long)?.lines.last).dropLast(2).split(separator: " ").last.map(String.init)
        XCTAssertTrue(words(Self.long).contains(try XCTUnwrap(last)), "No word is cut in two")
    }

    // MARK: Time to read

    func testReadingTakesFiftyMillisecondsALetterAndNeverLessThanASecond() throws {
        XCTAssertEqual(try XCTUnwrap(SlipText.pieces(of: "Done.").first).readingTime, .milliseconds(1200))
        let sentence = "Open the File menu and choose Export."
        XCTAssertEqual(try XCTUnwrap(SlipText.pieces(of: sentence).first).readingTime, .milliseconds(50 * sentence.count))
    }

    /// A Chinese sign is a whole word.
    func testSignsThatAreWordsTakeLonger() throws {
        let slip = try XCTUnwrap(SlipText.pieces(of: "点击右上角的分享按钮，然后选择导出").first)
        XCTAssertGreaterThan(slip.readingTime, .milliseconds(2200))
    }

    /// Nobody waits for it: it is done for a sentence that is about to be read.
    func testBreakingIsQuick() {
        _ = SlipText.pieces(of: Self.long)
        // The fastest one: another process can only make it longer.
        let times = (0 ..< 20).map { _ in ContinuousClock().measure { _ = SlipText.pieces(of: Self.long + ".") } }
        XCTAssertLessThan(times.min() ?? .seconds(1), .milliseconds(12))
        print("Broken into lines in \(times.sorted()[10]), the fastest \(times.min() ?? .zero)")
    }
}
