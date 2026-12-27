import AppKit
import XCTest
@testable import WispMath

final class MathTextTests: XCTestCase {
    private let face = MathTypeface(font: NSFont.systemFont(ofSize: 25, weight: .heavy))
    private let ink = MathTint(0x2A1A2E)

    override func setUp() async throws { await MathRenderer.warmUp() }

    // MARK: Finding math

    func testDollarsAreMathOnlyWhenTheyLookLikeIt() {
        XCTAssertEqual(MathText.runs(in: "If $T$ is onto"), [.text("If "), .math("T"), .text(" is onto")])
        XCTAssertEqual(MathText.runs(in: "It costs $5 and $10"), [.text("It costs $5 and $10")])
        XCTAssertEqual(MathText.runs(in: "Pay $5"), [.text("Pay $5")])
        XCTAssertEqual(MathText.runs(in: #"\$3 for $x$"#), [.text("$3 for "), .math("x")])
        XCTAssertEqual(MathText.runs(in: #"\(x\) and $$y$$"#), [.math("x"), .text(" and "), .math("y")])
        XCTAssertEqual(MathText.runs(in: #"cut off $\lambda"#), [.text("cut off "), .math(#"\lambda"#)], "a label may have been cut")
        XCTAssertEqual(MathText.runs(in: "$$"), [.text("$$")])
        XCTAssertEqual(MathText.runs(in: "$a$$b$"), [.math("a"), .math("b")])
        XCTAssertEqual(MathText.runs(in: #"$a \\$"#), [.math(#"a \\"#)], "a line break is not an escape")
        for money in ["$5-$10", "US$5 vs CA$7", "$ x $", "a $ b"] { XCTAssertEqual(MathText.runs(in: money), [.text(money)]) }
        XCTAssertFalse(MathText.hasMath("plain"))
        XCTAssertTrue(MathText.hasMath("$x$"))
    }

    func testItReadsAloudWithoutMarkup() {
        XCTAssertEqual(MathText.spoken(#"If $T^2 = 0$, then $\ker T \ne 0$"#), "If T² = 0, then ker T ≠ 0")
    }

    // MARK: Lines

    func testMathSitsOnTheBaselineOfTheWords() throws {
        let block = MathText.block("H$H$", MathTypeface(font: NSFont.systemFont(ofSize: 200, weight: .heavy)), width: 2_000)
        let pixels = Pixels(Int(block.size.width), Int(block.size.height)) { block.draw(in: $0, at: .zero, ink) }
        func bottom(_ columns: Range<Int>) -> Int? { (0..<pixels.height).last { y in columns.contains { pixels[$0, y].alpha > 127 } } }
        // The left stem of the word, and the right stem of the formula.
        let (word, math) = (try XCTUnwrap(bottom(0..<40)), try XCTUnwrap(bottom(pixels.width - 40..<pixels.width)))
        XCTAssertEqual(Double(word), Double(math), accuracy: 6)
        XCTAssertEqual(Double(word), block.baseline, accuracy: 3)
    }

    func testWordsWrapAndNothingIsWiderThanAsked() {
        let text = #"Since $T - \lambda I$ is not injective, some $v \ne 0$ is sent to $0$, so $\lambda$ is an eigenvalue"#
        for width in [160, 200, 320, 900] as [CGFloat] {
            let block = MathText.block(text, face, width: width, isBalanced: true)
            XCTAssertLessThanOrEqual(block.size.width, width + 1)
            XCTAssertGreaterThan(block.lineCount, 0)
        }
        XCTAssertGreaterThan(MathText.block(text, face, width: 200).lineCount, MathText.block(text, face, width: 900).lineCount)
    }

    func testAMeasuredBlockBreaksTheSameWayWhenDrawnAtItsOwnWidth() {
        for text in [#"The kernel of $T$ is a subspace of $V$"#, "Everyone who is on the call moves to the new room", #"$\frac{a}{b}$ over $\sum_i x_i$ and more"#] {
            let measured = MathText.block(text, face, width: 150, isBalanced: true)
            let drawn = MathText.block(text, face, width: measured.size.width + 0.5)
            XCTAssertEqual(drawn.lineCount, measured.lineCount, text)
            XCTAssertEqual(drawn.size.height, measured.size.height, accuracy: 0.5, text)
        }
    }

    func testTallMathMakesRoomForItself() throws {
        let plain = MathText.block("a $x$ b", face, width: 900)
        let text = #"a $\begin{pmatrix} 1 \\ 2 \\ 3 \end{pmatrix}$ b"#
        let tall = MathText.block(text, face, width: 900)
        XCTAssertGreaterThan(tall.size.height, plain.size.height * 2)
        let margin = 30
        let ink = try XCTUnwrap(Pixels(Int(tall.size.width) + 60, Int(tall.size.height) + 60) { tall.draw(in: $0, at: CGPoint(x: margin, y: margin), self.ink) }.ink)
        XCTAssertGreaterThanOrEqual(ink.minY, CGFloat(margin) - 1)
        XCTAssertLessThanOrEqual(ink.maxY, CGFloat(margin) + tall.size.height + 1)
    }

    func testMathTooWideForItsBoxShrinks() {
        let block = MathText.block(#"$a_1 + a_2 + a_3 + a_4 + a_5 + a_6 + a_7 + a_8$"#, face, width: 120, mayStretch: true)
        XCTAssertLessThanOrEqual(block.size.width, 217, "a little wider than asked first, then smaller")
        XCTAssertGreaterThan(block.size.width, 120)
        XCTAssertEqual(block.lineCount, 1)
        let again = MathText.block(#"$a_1 + a_2 + a_3 + a_4 + a_5 + a_6 + a_7 + a_8$"#, face, width: block.size.width)
        XCTAssertEqual(again.size.width, block.size.width, accuracy: 1.5, "drawn as it was measured")
    }

    /// Whoever measured the words may have done it in another type, and a word that is broken anywhere is hard to read.
    func testAWordIsNotBrokenForAFewPoints() {
        let word = MathText.block("nonconstant", face, width: 2_000).size.width
        let block = MathText.block("for some nonconstant $p$", face, width: word - 9, mayStretch: true)
        XCTAssertEqual(block.size.width, word, accuracy: 2)
        XCTAssertEqual(MathText.block("for some nonconstant $p$", face, width: block.size.width).lineCount, block.lineCount)
    }

    /// Mixed labels stand next to plain ones, so a line of theirs is just as tall.
    func testALineWithSmallMathIsAsTallAsOneWithout() {
        let face = MathTypeface(font: NSFont.systemFont(ofSize: 13.5, weight: .medium), rowHeight: 19)
        XCTAssertEqual(MathText.block("Take $v$ in $V$", face, width: 300).size.height, 19, accuracy: 0.01)
        XCTAssertEqual(MathText.block("Take v in V", face, width: 300).size.height, 19, accuracy: 0.01)
    }

    func testParagraphsStartNewLines() {
        let small = MathTypeface(font: NSFont.systemFont(ofSize: 12))
        let block = MathText.block([.init("1843", face), .init("$i^2 = -1$", small)], width: 900)
        XCTAssertEqual(block.lineCount, 2)
        XCTAssertGreaterThan(block.rowHeights[0], block.rowHeights[1])
    }

    func testBrokenMathBecomesWords() {
        let block = MathText.block(#"see $\frac{a}{$ here"#, face, width: 900)
        XCTAssertGreaterThan(block.size.width, 50)
        XCTAssertEqual(MathText.block("", face, width: 100).size, .zero)
    }

    func testLabelsAreFast() {
        let clock = ContinuousClock()
        let time = clock.measure { for index in 0..<100 { _ = MathText.block("Map $T_{\(index)}$ is onto", face, width: 200, isBalanced: true) } }
        XCTAssertLessThan(time, .milliseconds(1_000))
        let again = clock.measure { for index in 0..<100 { _ = MathText.block("Map $T_{\(index)}$ is onto", face, width: 200, isBalanced: true) } }
        XCTAssertLessThan(again, .milliseconds(20))
    }
}
