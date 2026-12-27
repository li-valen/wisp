import CoreGraphics
import WispMath
import XCTest
@testable import WispCanvas

/// Lines of math: where they go, and what the pen adds to them.
final class MathLinesTests: XCTestCase {
    private let size = CGSize(width: 900, height: 560)
    private let proof = MathBoard(stream: #"""
    @board math "Eigenvalues of a projection"
    @math "P^2 = P" "a projection"
    @math "Pv = \lambda v" "with $v \ne 0$"
    @math "P^2 v = \lambda^2 v" "apply $P$ again"
    @math "\lambda^2 - \lambda = 0" "since $P^2 = P$"
    @math "\lambda \in \{0, 1\}"
    """#)

    private func laidOut(_ board: MathBoard, _ size: CGSize? = nil) -> [LaidOutMathBoard] {
        let laidOut = MathBoardLayout.layout(board, in: size ?? self.size)
        return [laidOut, laidOut.growing(), laidOut.settled()]
    }

    private func board(_ lines: [(String, String)], title: String = "") -> MathBoard {
        lines.reduce(MathBoard(kind: .math, title: title)) { $0.applying(.math(latex: $1.0, note: $1.1)) }
    }

    // MARK: Layout

    func testRelationsLineUp() {
        for laidOut in laidOut(proof) {
            let relations = laidOut.rows.compactMap(\.relation)
            XCTAssertEqual(relations.count, 5)
            for x in relations { XCTAssertEqual(x, relations[0], accuracy: 0.01) }
        }
    }

    func testRowsStackWithoutOverlapInsideTheSheet() {
        let tall = #"\begin{pmatrix} 1 & 2 \\ 3 & 4 \\ 5 & 6 \end{pmatrix} x = b"#
        let many = board((0 ..< 12).map { ($0 % 4 == 0 ? tall : "x_{\($0)} = \($0)", "step \($0)") }, title: "Many")
        for (board, size) in [(proof, size), (many, size), (proof, CGSize(width: 400, height: 760)), (many, CGSize(width: 440, height: 300))] {
            for laidOut in laidOut(board, size) {
                XCTAssertEqual(laidOut.rows.count, board.lines.count)
                for (row, next) in zip(laidOut.rows, laidOut.rows.dropFirst()) { XCTAssertGreaterThanOrEqual(next.frame.minY, row.frame.maxY - 0.01) }
                let sheet = CGRect(origin: .zero, size: laidOut.size).insetBy(dx: -0.5, dy: -0.5)
                for row in laidOut.rows {
                    XCTAssertTrue(sheet.contains(row.frame), "\(row.frame) in \(laidOut.size)")
                    let room = row.frame.insetBy(dx: -1, dy: -1)
                    XCTAssertTrue(room.contains(row.math), "\(row.id): \(row.math) in \(row.frame)")
                    if let note = row.note { XCTAssertTrue(room.contains(note.frame), "\(row.id): \(note.frame) in \(row.frame)") }
                }
            }
        }
    }

    func testReasonsStandInOneColumnBehindTheMargin() throws {
        for laidOut in laidOut(proof) {
            let margin = try XCTUnwrap(laidOut.margin)
            let notes = laidOut.rows.compactMap(\.note)
            XCTAssertEqual(notes.count, 4)
            XCTAssertEqual(Set(notes.map { $0.frame.minX.rounded() }).count, 1)
            XCTAssertLessThan(laidOut.rows.map(\.math.maxX).max() ?? 0, margin - 8)
            XCTAssertGreaterThan(notes[0].frame.minX, margin + 8)
        }
        XCTAssertNil(MathBoardLayout.layout(proof, in: CGSize(width: 400, height: 700)).margin, "a narrow board has them under its lines")
        XCTAssertNil(MathBoardLayout.layout(board([("x = y", "")]), in: size).margin)
    }

    /// A reason is read together with its line, so its small letters are level with the minus signs of the line.
    func testReasonsAreLevelWithTheirLines() throws {
        let sums = board([(#"\sum_{i=1}^{n} a_i = b"#, "the sum"), (#"x_{f_{g}} = 1"#, "deep below"), (#"A = \begin{pmatrix} 1 \\ 2 \end{pmatrix}"#, "tall")])
        for board in [proof, sums] {
            for laidOut in laidOut(board) {
                for row in laidOut.rows {
                    guard let note = row.note, let formula = row.formulas.first else { continue }
                    let axis = formula.origin.y - MathRenderer.axis * formula.em
                    XCTAssertEqual(note.corner.y + note.text.middle * note.scale, axis, accuracy: 0.6, "\(row.id)")
                }
            }
        }
    }

    func testASingleReasonGoesUnderItsLine() throws {
        let laidOut = MathBoardLayout.layout(board([("a = b", ""), ("= c", "why"), ("= d", "")]), in: size).settled()
        XCTAssertNil(laidOut.margin)
        XCTAssertGreaterThan(try XCTUnwrap(laidOut.rows[1].note).frame.minY, laidOut.rows[1].math.maxY)
    }

    /// One long line must not push the reasons of all others to the far side of the sheet.
    func testALineMuchLongerThanTheOthersCarriesItsReasonUnderneath() throws {
        let lines = [("a = b", "one"), ("a = c", "two"), (#"a = \{ x \in X \mid x + x + x + x + x + x + x + x + x + x + x = 0 \}"#, "three"), ("a = d", "four")]
        let laidOut = MathBoardLayout.layout(board(lines), in: size).settled()
        let margin = try XCTUnwrap(laidOut.margin)
        XCTAssertGreaterThan(laidOut.rows[2].math.maxX, margin)
        XCTAssertGreaterThan(try XCTUnwrap(laidOut.rows[2].note).frame.minY, laidOut.rows[2].math.maxY)
        for index in [0, 1, 3] { XCTAssertLessThan(try XCTUnwrap(laidOut.rows[index].note).frame.minX - laidOut.rows[index].math.maxX, 160) }
        // The margin line stops for it.
        let line = try XCTUnwrap(laidOut.elements(.light).first { $0.key == .axis })
        XCTAssertEqual(line.parts.count, 2)
        for case let .stroke(_, path, _, _) in line.parts { XCTAssertFalse(path.boundingBoxOfPath.intersects(laidOut.rows[2].math)) }
    }

    func testStepsOfAReductionStartAtTheSamePlace() {
        let steps = [(#"A \xrightarrow{R_2 \to R_2 - 3R_1} B"#, ""), (#"\xrightarrow{f} B"#, ""), (#"\xrightarrow{R_1} B"#, "")]
        let laidOut = MathBoardLayout.layout(board(steps), in: size)
        let ends = laidOut.rows.map(\.math.maxX)
        XCTAssertLessThan((ends.max() ?? 0) - (ends.min() ?? 0), 0.1, "the arrows are as long, so what comes after them lines up")
    }

    /// A phone's width: left sides go on their own lines before anything gets hard to read.
    func testANarrowBoardStacksItsLinesBeforeItShrinks() throws {
        let wide = #"\begin{pmatrix} I & 0 \\ -C A^{-1} & I \end{pmatrix} \begin{pmatrix} A & B \\ C & D \end{pmatrix} = \begin{pmatrix} A & B \\ 0 & D - C A^{-1} B \end{pmatrix}"#
        let laidOut = MathBoardLayout.layout(board([(wide, "a product"), (#"\det M = \det(A) \det(D - C A^{-1} B)"#, "so")]), in: CGSize(width: 380, height: 700)).settled()
        XCTAssertGreaterThanOrEqual(laidOut.em, MathBoardLayout.readableSize)
        let formulas = laidOut.rows[0].formulas
        XCTAssertGreaterThan(formulas[1].origin.y, formulas[0].frame.maxY, "the right side is under the left one")
        XCTAssertEqual(Set(laidOut.rows.compactMap { $0.note?.frame.minX.rounded() }).count, 1, "all reasons start at one place")
        XCTAssertTrue(laidOut.rows.allSatisfy { $0.math.maxX <= laidOut.size.width })
    }

    func testALongLineBreaksAtItsRelations() {
        let long = #"\det(AB) = \sum_{\sigma \in S_n} \operatorname{sgn}(\sigma) \prod_{i} (AB)_{i\sigma(i)} = \sum_{f} \prod_i a_{i f(i)} \det(B_f) = \det(A) \sum_{\sigma} \operatorname{sgn}(\sigma) \prod_i b_{\sigma(i) i} = \det(A) \det(B)"#
        let laidOut = MathBoardLayout.layout(board([(long, "")]), in: CGSize(width: 480, height: 500))
        XCTAssertGreaterThan(Set(laidOut.rows[0].formulas.map { $0.origin.y.rounded() }).count, 2)
        XCTAssertGreaterThanOrEqual(laidOut.em, MathBoardLayout.readableSize)
    }

    func testLinesKeepTheirPlaceWhileMoreArrive() {
        let boards = proof.lines.indices.map { count in
            MathBoardLayout.layout(board(proof.lines[...count].map { ($0.latex, $0.note) }, title: proof.title), in: size).growing()
        }
        for (before, after) in zip(boards.dropFirst(), boards.dropFirst(2)) {
            XCTAssertEqual(before.em, after.em, "a short proof does not change size as it grows")
            XCTAssertEqual(before.rows[0].frame.minY, after.rows[0].frame.minY)
            XCTAssertLessThan(before.size.height, after.size.height, "the paper grows with it")
        }
        XCTAssertGreaterThan(boards[4].settled().em, boards[4].em)
    }

    func testOddBoardsAreFine() {
        let boards = [
            board([]), board([], title: "Only a title"), board([("x", "")]), board([("", "")], title: "t"), board([(#"\nope{"#, "$")], title: "t"),
            board([(String(repeating: "x + ", count: 90) + "x", String(repeating: "why ", count: 60))], title: String(repeating: "long ", count: 40)),
        ]
        for board in boards {
            for size in [size, CGSize(width: 40, height: 30), .zero, CGSize(width: CGFloat.nan, height: 10), CGSize(width: 5_000, height: 80)] {
                for laidOut in laidOut(board, size) {
                    XCTAssertTrue(laidOut.rows.allSatisfy { !$0.frame.isNull && $0.frame.height.isFinite })
                    _ = laidOut.elements(.light)
                }
            }
        }
    }

    // MARK: Broken LaTeX

    func testLaTeXThatDoesNotParseIsShownAsWords() throws {
        let broken = [#"\frac{\det(A)}{\det(B"#, #"\ker T = \left\{ v"#, #"\mystery{x} + \sqrt{2}"#, #"\\\\\"#]
        let laidOut = MathBoardLayout.layout(board(broken.map { ($0, "") }), in: size)
        XCTAssertEqual(laidOut.rows.count, broken.count)
        for (row, latex) in zip(laidOut.rows, broken) {
            XCTAssertTrue(row.formulas.isEmpty, latex)
            XCTAssertNotNil(row.words, latex)
            XCTAssertFalse(MathRenderer.readable(latex).contains("\\"), latex)
        }
    }

    // MARK: Ink

    func testOnlyTheLineTheVoiceIsOnIsRinged() throws {
        XCTAssertFalse(MathBoardLayout.layout(proof, in: size).elements(.light).contains { $0.key == .focusRing("5") })
        let laidOut = MathBoardLayout.layout(proof.focusing("2"), in: size).settled()
        let elements = laidOut.elements(.dark)
        let ring = try XCTUnwrap(elements.first { $0.key == .focusRing("2") })
        guard case let .stroke(_, path, color, _)? = ring.parts.first else { return XCTFail("no ring") }
        XCTAssertEqual(color, CanvasTheme.dark.accent)
        XCTAssertTrue(path.boundingBoxOfPath.contains(laidOut.rows[1].math))
        let ink = laidOut.rows[1].ink
        XCTAssertGreaterThan(ink.minX - path.boundingBoxOfPath.minX, laidOut.em * 0.35)
        XCTAssertGreaterThan(path.boundingBoxOfPath.maxX - ink.maxX, laidOut.em * 0.35, "a slanted letter at the end has room too")
        for row in [laidOut.rows[0], laidOut.rows[2]] { XCTAssertFalse(path.boundingBoxOfPath.intersects(row.math), "it keeps off the lines next to it") }
        XCTAssertFalse(MathBoardLayout.layout(proof.focusing("nothing"), in: size).elements(.light).contains { $0.key == .focusRing("nothing") })
    }

    func testTheRingKeepsOffTheReasonUnderIt() throws {
        for (index, size) in [CGSize(width: 400, height: 760), CGSize(width: 380, height: 420)].enumerated() {
            let laidOut = MathBoardLayout.layout(proof.focusing("2"), in: size).settled()
            let ring = try XCTUnwrap(laidOut.elements(.light).first { $0.key == .focusRing("2") })
            guard case let .stroke(_, path, _, _)? = ring.parts.first else { return XCTFail("no ring") }
            // The type of a row starts a little below its top.
            let note = try XCTUnwrap(laidOut.rows[1].note).frame.insetBy(dx: 0, dy: 3)
            XCTAssertFalse(path.boundingBoxOfPath.intersects(note), "\(index)")
        }
    }

    func testEveryPartHasAKeyOfItsOwn() {
        let keys = MathBoardLayout.layout(proof.focusing("1"), in: size).elements(.light).map(\.key)
        XCTAssertEqual(Set(keys).count, keys.count)
    }

    /// The colors that math boards use for text, on every ground they use them on.
    func testEverythingIsLegible() {
        for theme in [CanvasTheme.light, .dark] {
            let highlight = theme.accent.opacity(0.3).over(theme.paper)
            for text in [theme.ink, theme.softInk, theme.sage.ink, theme.lilac.ink, theme.coral.ink] {
                XCTAssertGreaterThanOrEqual(text.contrast(with: theme.paper), 4.5)
                XCTAssertGreaterThanOrEqual(text.contrast(with: theme.paperShade), 4.5)
            }
            XCTAssertGreaterThanOrEqual(theme.ink.contrast(with: highlight), 4.5)
        }
    }

    func testVoiceOverReadsTheLines() {
        XCTAssertTrue(MathBoardLayout.layout(proof, in: size).spokenSummary.hasPrefix("Eigenvalues of a projection. P² = P, a projection. Pv = λv, with v ≠ 0"))
    }

    // MARK: Speed

    func testABoardIsLaidOutAndDrawnInTime() throws {
        _ = laidOut(proof)
        let time = ContinuousClock().measure { for _ in 0 ..< 20 { _ = MathBoardLayout.layout(proof, in: size).settled().elements(.light) } } / 20
        let elements = MathBoardLayout.layout(proof, in: size).settled().elements(.dark)
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 1800, height: 1120, bitsPerComponent: 8, bytesPerRow: 0, space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.concatenate(CGAffineTransform(a: 2, b: 0, c: 0, d: -2, tx: 0, ty: 1120))
        elements.forEach { $0.draw(in: context, .init()) }
        let frame = ContinuousClock().measure { for _ in 0 ..< 20 { elements.forEach { $0.draw(in: context, .init(progress: 0.7)) } } } / 20
        print("math board: layout and ink \(time), one frame \(frame)")
        #if DEBUG
        XCTAssertLessThan(time, .milliseconds(60))
        XCTAssertLessThan(frame, .milliseconds(60))
        #else
        XCTAssertLessThan(time, .milliseconds(6))
        XCTAssertLessThan(frame, .milliseconds(8), "it has to keep up with the screen")
        #endif
    }
}
