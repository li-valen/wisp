import XCTest
@testable import WispMath

/// The brackets, arrows and signs that are drawn here and not by SwiftMath.
final class MathSignsTests: XCTestCase {
    private let em: CGFloat = 200

    override func setUp() async throws { await MathRenderer.warmUp() }

    private func pixels(_ latex: String, weight: CGFloat = MathRenderer.displayWeight) -> Pixels {
        let drawing = MathRenderer.drawing(latex, size: em, color: .black, weight: weight)
        XCTAssertFalse(drawing.isPlain, latex)
        return Pixels(Int(drawing.size.width) + 40, Int(drawing.size.height) + 40) { drawing.draw(in: $0, at: CGPoint(x: 20, y: 20)) }
    }

    private func column(_ rows: Int, _ letters: [String] = ["x", "y", "g", "0", "T"]) -> String {
        (0 ..< rows).map { letters[$0 % letters.count] }.joined(separator: #" \\ "#)
    }

    // MARK: Matrices

    /// Whatever is in them, matrices with as many rows are as tall.
    func testMatricesWithAsManyRowsAreAsTall() throws {
        for rows in 2 ... 5 {
            let heights = try [("pmatrix", ["1", "0"]), ("bmatrix", ["x", "y", "z"]), ("Bmatrix", ["u", "w"]), ("vmatrix", ["a", "g"]), ("Vmatrix", ["f", "b"])].map { name, letters in
                try XCTUnwrap(pixels(#"\begin{\#(name)} \#(column(rows, letters)) \end{\#(name)}"#).ink).height
            }
            // The tips of a round bracket are so fine that their last point or two is faint.
            XCTAssertLessThanOrEqual((heights.max() ?? 0) - (heights.min() ?? 0), 5, "\(rows) rows: \(heights)")
        }
    }

    /// A superscript makes its row taller. The matrix next to it then gets the same rows, so that the two still match.
    func testMatricesInOneFormulaShareTheirRows() throws {
        let picture = pixels(#"\begin{bmatrix} A^{T^2} \\ B \end{bmatrix} \begin{bmatrix} x \\ y \end{bmatrix} = \begin{bmatrix} u \\ v \end{bmatrix}"#)
        let ink = try XCTUnwrap(picture.ink)
        /// Every column that is inked from the top to the bottom is a stem.
        let stems = (Int(ink.minX) ..< Int(ink.maxX)).filter { x in
            let inked = (Int(ink.minY) ..< Int(ink.maxY)).filter { picture[x, $0].alpha > 127 }.count
            return Double(inked) > Double(ink.height) * 0.98
        }
        let groups = stems.reduce(into: [Int]()) { starts, x in if x - (starts.last ?? -99) > 30 { starts.append(x) } }
        XCTAssertEqual(groups.count, 6, "three matrices, two brackets each")
    }

    func testEntriesKeepClearOfTheirBrackets() throws {
        for (name, least) in [("Vmatrix", 0.15), ("vmatrix", 0.15), ("bmatrix", 0.1)] {
            let whole = pixels(#"\begin{\#(name)} w \\ w \\ w \end{\#(name)}"#)
            let ink = try XCTUnwrap(whole.ink)
            let row = Int(ink.midY)
            let inked = (Int(ink.minX) ..< Int(ink.maxX)).filter { x in (row - 30 ... row + 60).contains { whole[x, $0].alpha > 127 } }
            let gaps = zip(inked, inked.dropFirst()).map { $1 - $0 - 1 }.filter { $0 > 0 }.sorted()
            XCTAssertGreaterThan(Double(gaps.last ?? 0), Double(em) * least, name)
            XCTAssertGreaterThan(Double(gaps.dropLast().last ?? 0), Double(em) * least, name)
        }
    }

    /// In an augmented matrix the line between the columns is as long in every matrix, and the one between rows reaches past
    /// the letters.
    func testLinesInAMatrixReachPastItsLetters() throws {
        let layout = MathRenderer.formula(#"\begin{array}{c|c} A & B \\ \hline C & D \end{array}"#).whole
        let rules = layout.pieces.compactMap { piece -> CGRect? in if case let .rule(rect) = piece.shape { rect } else { nil } }
        let (level, upright) = (try XCTUnwrap(rules.first { $0.width > $0.height }), try XCTUnwrap(rules.first { $0.height > $0.width }))
        XCTAssertEqual(level.width, layout.width, accuracy: 0.001)
        XCTAssertGreaterThan(upright.height, (layout.ascent + layout.descent) * 0.9)
        let plain = MathRenderer.formula(#"\begin{matrix} A & B \\ C & D \end{matrix}"#).whole
        XCTAssertGreaterThan(layout.width, plain.width + 0.4)
    }

    // MARK: Brackets

    /// Large brackets are put together from pieces, and nobody should be able to tell.
    func testTallBracketsHaveNoSteps() throws {
        for (open, close) in [("(", ")"), ("[", "]"), (#"\{"#, #"\}"#), (#"\lfloor"#, #"\rfloor"#), (#"\lceil"#, #"\rceil"#)] {
            for rows in 2 ... 7 {
                let picture = pixels(#"\left\#(open) \begin{matrix} \#(column(rows)) \end{matrix} \right\#(close)"#, weight: 0)
                let ink = try XCTUnwrap(picture.ink)
                let (top, bottom) = (Int(ink.minY + ink.height * 0.1), Int(ink.maxY - ink.height * 0.1))
                for isLeft in [true, false] {
                    let edge = (top ..< bottom).map { y -> Int in
                        let row = Int(ink.minX) ..< Int(ink.maxX)
                        return (isLeft ? row.first { picture[$0, y].alpha > 127 } : row.last { picture[$0, y].alpha > 127 }) ?? -1
                    }
                    let steps = zip(edge, edge.dropFirst()).map { abs($1 - $0) }
                    // The point in the middle of a brace is meant to be steep.
                    let middle = open == #"\{"# ? steps.count / 2 - 16 ... steps.count / 2 + 16 : 0 ... 0
                    let worst = steps.enumerated().filter { !middle.contains($0.offset) }.map(\.element).max() ?? 0
                    XCTAssertLessThanOrEqual(worst, 1, "\(open) with \(rows) rows, left \(isLeft)")
                }
            }
        }
    }

    func testSquareBracketsHaveOneWeightAtEverySize() throws {
        let stems = try (2 ... 7).map { rows -> Int in
            let picture = pixels(#"\begin{bmatrix} \#(column(rows)) \end{bmatrix}"#)
            let ink = try XCTUnwrap(picture.ink)
            let y = Int(ink.midY)
            return (Int(ink.minX) ..< Int(ink.maxX)).prefix { picture[$0, y].alpha > 127 }.count
        }
        XCTAssertLessThanOrEqual((stems.max() ?? 0) - (stems.min() ?? 0), 1, "\(stems)")
        XCTAssertEqual(Double(stems[0]) / Double(em), 0.072, accuracy: 0.012, "as strong as the letters")
    }

    // MARK: Arrows

    func testTheShaftOfALongArrowIsEven() throws {
        let labels = [#"R_2 \to R_2 - 3R_1"#, "f", #"\varphi \circ \psi \circ \chi \circ \rho"#]
        for name in ["xrightarrow", "xleftarrow", "xmapsto", "xhookrightarrow", "xtwoheadrightarrow", "xRightarrow"] {
            for label in labels {
                let layout = MathRenderer.formula(#"\\#(name){\#(label)}"#).whole
                let drawing = MathRenderer.drawing(#"\\#(name){\#(label)}"#, size: em, color: .black)
                let picture = Pixels(Int(drawing.size.width), Int(drawing.size.height)) { drawing.draw(in: $0, at: .zero) }
                // Around the axis, where only the arrow is, and away from its two ends.
                let rows = Int(drawing.axis - em * 0.1) ... min(Int(drawing.axis + em * 0.1), picture.height - 1)
                let ends = (from: Int(em * 0.45), to: Int(layout.width * em - em * 0.62))
                guard ends.from < ends.to else { continue }
                let thickness = Set((ends.from ..< ends.to).map { x in rows.filter { picture[x, $0].alpha > 127 }.count })
                XCTAssertEqual(thickness.count, 1, "\(name) \(label): \(thickness)")
            }
        }
    }

    func testAnArrowCanBeMadeAsLongAsAnother() {
        let long = MathRenderer.formula(#"\xrightarrow{R_2 \to R_2 - 3R_1} A"#)
        let short = MathRenderer.formula(#"\xrightarrow{f} A"#)
        let same = MathRenderer.formula(#"\xrightarrow{f} A"#, arrowWidth: long.arrow ?? 0)
        XCTAssertLessThan(short.whole.width, long.whole.width - 1)
        XCTAssertEqual(same.whole.width, long.whole.width, accuracy: 0.001)
        XCTAssertNil(MathRenderer.formula("f = g").arrow)
    }

    // MARK: Signs

    /// The stroke has to be seen outside of the triangle, and the inside must not fill up.
    func testAStruckTriangleIsNotABlot() throws {
        for (plain, struck) in [(#"\trianglelefteq"#, #"\ntrianglelefteq"#), (#"\triangleleft"#, #"\ntriangleleft"#), (#"\trianglerighteq"#, #"\not\trianglerighteq"#)] {
            let (a, b) = (pixels(plain), pixels(struck))
            let (first, second) = (try XCTUnwrap(a.ink), try XCTUnwrap(b.ink))
            XCTAssertGreaterThan(second.height, first.height + em * 0.18, struck)
            let inked = (0 ..< b.width * b.height).filter { b[$0 % b.width, $0 / b.width].alpha > 127 }.count
            XCTAssertLessThan(Double(inked) / Double(first.width * first.height), 0.5, struck)
        }
        XCTAssertEqual(
            MathRenderer.formula(#"H \ntrianglelefteq G"#).whole.width, MathRenderer.formula(#"H \trianglelefteq G"#).whole.width, accuracy: 0.01,
            "it is spaced like the sign without the stroke"
        )
    }

    func testCalligraphicLettersAreNotTheScriptOnes() {
        let (plain, script) = (MathRenderer.formula(#"\mathcal{B}"#).whole, MathRenderer.formula(#"\mathscr{B}"#).whole)
        XCTAssertLessThan(plain.width, script.width * 0.8)
        XCTAssertFalse(MathRenderer.drawing(#"[I]_{\mathcal{B}}^{\mathcal{C}}"#, size: 20, color: .black).isPlain)
        XCTAssertFalse(MathRenderer.drawing(#"\mathcal{O}_X(U), \mathcal{abc}"#, size: 20, color: .black).isPlain)
    }

    // MARK: Spacing

    private func width(_ latex: String) -> CGFloat { MathRenderer.formula(latex).whole.width }

    func testAColonStandsClearOfWhatComesAfterIt() {
        XCTAssertGreaterThan(width(#"T \colon V"#) - width("T") - width("V") - width(#"\mathord{:}"#), 0.3)
        XCTAssertEqual(width(#"T: V \to W"#), width(#"T \colon V \to W"#), accuracy: 0.001)
    }

    func testASlashIsAsCloseToANameAsToALetter() {
        XCTAssertEqual(width(#"G/\ker"#), width("G/") + width(#"\ker"#), accuracy: 0.03)
        XCTAssertGreaterThan(width(#"2 \ker"#), width("2") + width(#"\ker"#) + 0.1)
    }

    func testTheBracesOfASetHaveRoomInside() {
        XCTAssertGreaterThan(width(#"\{ x \mid y \}"#), width(#"\{\!\, x \mid y \,\!\}"#) - 0.001)
        XCTAssertEqual(width(#"\{ x, y \}"#), width(#"\{"#) + width("x, y") + width(#"\}"#), accuracy: 0.05)
        XCTAssertGreaterThan(width(#"\{ x : y \}"#), width(#"\{"#) + width("x : y") + width(#"\}"#) + 0.25)
    }

    func testASumKeepsOffTheBracketNextToIt() {
        let apart = width(#"\sum_{f}"#) + width(#"\Bigl("#) + width("a")
        XCTAssertGreaterThan(width(#"\sum_{f} \Bigl( a"#), apart + 0.1)
        XCTAssertGreaterThan(width(#"\Bigl( \prod_{i}"#), width(#"\Bigl("#) + width(#"\prod_{i}"#) + 0.1)
    }

    /// The label of an arrow is small type, and still has the space around its signs.
    func testLabelsOnArrowsKeepTheSpaceAroundTheirSigns() throws {
        let label = try MathComposer(isDisplay: false).layout(LaTeXParser.parse("R_2 - 3R_1")).width * 0.7
        XCTAssertGreaterThan(try XCTUnwrap(MathRenderer.formula(#"\xrightarrow{R_2 - 3R_1} A"#).arrow), label + 0.5)
    }
}
