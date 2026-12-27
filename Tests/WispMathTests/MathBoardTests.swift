import XCTest
@testable import WispMath

final class MathBoardTests: XCTestCase {
    private let size = CGSize(width: 960, height: 600)
    private let proof = MathBoard(title: "Eigenvalues of a projection")
        .adding(#"P^2 = P"#, note: "a projection")
        .adding(#"Pv = \lambda v"#, note: #"with $v \ne 0$"#)
        .adding(#"P^2 v = \lambda^2 v"#, note: "apply $P$ again")
        .adding(#"\lambda^2 - \lambda = 0"#, note: "since $P^2 = P$")
        .adding(#"\lambda \in \{0, 1\}"#)

    override func setUp() async throws { await MathRenderer.warmUp() }

    private func laidOut(_ board: MathBoard, _ size: CGSize? = nil, settled: Bool = false) -> LaidOutMathBoard {
        MathBoardLayout.layout(board, in: size ?? self.size, isSettled: settled)
    }

    // MARK: Layout

    func testRelationsLineUp() {
        for settled in [false, true] {
            let board = laidOut(proof, settled: settled)
            let relations = board.rows.compactMap(\.relation)
            XCTAssertEqual(relations.count, 5)
            for x in relations { XCTAssertEqual(x, relations[0], accuracy: 0.01) }
        }
    }

    func testRowsStackWithoutOverlapInsideTheBoard() {
        let tall = #"\begin{pmatrix} 1 & 2 \\ 3 & 4 \\ 5 & 6 \end{pmatrix} x = b"#
        let many = (0..<12).reduce(MathBoard(title: "Many")) { board, index in board.adding(index % 4 == 0 ? tall : "x_{\(index)} = \(index)", note: "step \(index)") }
        for (board, size) in [(proof, size), (many, size), (proof, CGSize(width: 420, height: 760)), (many, CGSize(width: 480, height: 300))] {
            for settled in [false, true] {
                let laid = laidOut(board, size, settled: settled)
                XCTAssertEqual(laid.rows.count, board.lines.count)
                for (row, next) in zip(laid.rows, laid.rows.dropFirst()) { XCTAssertGreaterThanOrEqual(next.frame.minY, row.frame.maxY - 0.01) }
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5)
                for row in laid.rows {
                    XCTAssertTrue(bounds.contains(row.frame), "\(row.frame) in \(size)")
                    for piece in row.formulas { XCTAssertTrue(row.frame.insetBy(dx: -0.5, dy: -0.5).contains(piece.frame), "\(row.id): \(piece.frame) in \(row.frame)") }
                    if let note = row.note { XCTAssertTrue(row.frame.insetBy(dx: -0.5, dy: -0.5).contains(note.frame), "\(row.id): note") }
                }
            }
        }
    }

    func testNotesAreRightOfEveryFormula() throws {
        let board = laidOut(proof)
        let right = board.rows.flatMap(\.formulas).map(\.frame.maxX).max() ?? 0
        let notes = board.rows.compactMap(\.note)
        XCTAssertEqual(notes.count, 4)
        for note in notes { XCTAssertGreaterThan(note.frame.minX, right) }
        XCTAssertEqual(Set(notes.map { $0.frame.minX.rounded() }).count, 1)
    }

    func testALongLineBreaksAtItsRelations() {
        let long = #"\det(AB) = \sum_{\sigma \in S_n} \operatorname{sgn}(\sigma) \prod_{i} (AB)_{i\sigma(i)} = \sum_{f} \prod_i a_{i f(i)} \det(B_f) = \det(A) \sum_{\sigma} \operatorname{sgn}(\sigma) \prod_i b_{\sigma(i) i} = \det(A) \det(B)"#
        let board = laidOut(MathBoard(title: "Long").adding(long), CGSize(width: 640, height: 600))
        XCTAssertGreaterThan(board.rows[0].formulas.count, 2)
        XCTAssertGreaterThan(board.em, 20)
    }

    func testLinesKeepTheirPlaceWhileMoreArrive() {
        let boards = proof.lines.indices.map { count in
            proof.lines[...count].reduce(MathBoard(title: proof.title)) { $0.adding($1.latex, note: $1.note) }
        }.map { laidOut($0) }
        for (before, after) in zip(boards.dropFirst(), boards.dropFirst(2)) {
            XCTAssertEqual(before.em, after.em, "a short proof does not change size as it grows")
            XCTAssertEqual(before.rows[0].frame.minY, after.rows[0].frame.minY)
        }
        XCTAssertGreaterThan(laidOut(proof, settled: true).em, boards[4].em)
    }

    func testOddBoardsAreFine() {
        let boards = [
            MathBoard(), MathBoard(title: "Only a title"), MathBoard().adding("x"), MathBoard(title: "t").adding(""), MathBoard(title: "t").adding(#"\nope{"#, note: "$"),
            MathBoard(title: String(repeating: "long ", count: 40)).adding(String(repeating: "x + ", count: 90) + "x", note: String(repeating: "why ", count: 60)),
        ]
        for board in boards {
            for size in [size, CGSize(width: 40, height: 30), .zero, CGSize(width: CGFloat.nan, height: 10), CGSize(width: 5_000, height: 80)] {
                for settled in [false, true] {
                    let laid = laidOut(board, size, settled: settled)
                    XCTAssertTrue(laid.rows.allSatisfy { !$0.frame.isNull && $0.frame.height.isFinite })
                    _ = Pixels(80, 60) { MathBoardPainter(theme: .light, scene: .still(laid), cg: $0).paint() }
                }
            }
        }
    }

    func testThereIsALimitToTheLines() {
        let board = (0..<200).reduce(MathBoard()) { board, _ in board.adding("x") }
        XCTAssertEqual(board.lines.count, MathBoard.maxLines)
        XCTAssertEqual(MathBoard(title: "", lines: Array(repeating: ("x", ""), count: 200)), board)
    }

    // MARK: Focus

    func testTheVoiceIsOnTheNewestLineUntilItSaysOtherwise() {
        XCTAssertEqual(laidOut(proof).emphasis, "5")
        XCTAssertEqual(laidOut(proof.focusing("2")).emphasis, "2")
        XCTAssertEqual(laidOut(proof.focusing("nothing")).emphasis, "5")
        XCTAssertFalse(laidOut(proof).isQuiet)
        XCTAssertTrue(laidOut(proof.focusing("2")).isQuiet)
    }

    func testTheEmphasizedRowIsCoral() {
        let laid = laidOut(proof.focusing("2"))
        for theme in [MathTheme.light, .dark] {
            let pixels = Pixels(960, 600) { MathBoardPainter(theme: theme, scene: .still(laid), cg: $0).paint() }
            let corner = pixels[6, Int(laid.rows[1].frame.midY)]
            XCTAssertEqual([corner.red, corner.green, corner.blue], [0xFF, 0x6B, 0x4A])
            let other = pixels[6, Int(laid.rows[3].frame.midY)]
            XCTAssertNotEqual([other.red, other.green, other.blue], [0xFF, 0x6B, 0x4A])
        }
    }

    func testEverythingIsLegible() {
        for theme in [MathTheme.light, .dark] {
            for (text, fill) in [(theme.ink, theme.paper), (theme.quietInk, theme.paper), (theme.noteInk, theme.notes), (theme.quietNoteInk, theme.notes), (theme.onAccent, theme.accent)] {
                XCTAssertGreaterThanOrEqual(text.contrast(with: fill), 4.5, "\(text) on \(fill)")
            }
        }
    }

    // MARK: Motion

    func testLinesComeInOneAfterAnotherWithin280Milliseconds() {
        let motion = MathBoardMotion(laidOut(proof), at: 0)
        XCTAssertLessThan(motion.end, 0.28)
        let early = motion.scene(at: 0.06, isReduced: false)
        let progress = proof.lines.map { early.progress(of: $0.id) }
        XCTAssertEqual(progress, progress.sorted(by: >), "the first line leads")
        XCTAssertGreaterThan(progress[0], progress[4])
        let done = motion.scene(at: motion.end + 0.001, isReduced: false)
        XCTAssertTrue(proof.lines.allSatisfy { done.progress(of: $0.id) == 1 })
        XCTAssertEqual(done.emphasis["5"], 1)
    }

    func testOnlyNewLinesComeIn() {
        let first = laidOut(MathBoard(title: "t").adding("a = b"))
        let second = laidOut(MathBoard(title: "t").adding("a = b").adding("b = c"))
        let motion = MathBoardMotion(first, at: 0).advanced(to: second, at: 10)
        let scene = motion.scene(at: 10.01, isReduced: false)
        XCTAssertEqual(scene.progress(of: "1"), 1)
        XCTAssertLessThan(scene.progress(of: "2"), 1)
        XCTAssertGreaterThan(scene.emphasis["1"] ?? 0, 0, "coral is still leaving the first line")
        XCTAssertLessThanOrEqual(motion.end - 10, 0.28)
    }

    func testNothingJumpsWhenALineArrivesMidway() {
        let boards = [1, 2, 3].map { count in laidOut(proof.lines[..<count].reduce(MathBoard(title: "t")) { $0.adding(#"\frac{a}{b} \begin{pmatrix} 1 \\ 2 \\ 3 \\ 4 \end{pmatrix}"# + $1.latex) }) }
        let motion = MathBoardMotion(boards[0], at: 0).advanced(to: boards[1], at: 1)
        let before = motion.scene(at: 1.05, isReduced: false).board
        let after = motion.advanced(to: boards[2], at: 1.05).scene(at: 1.05, isReduced: false).board
        XCTAssertEqual(before.rows[0].frame.midY, after.rows[0].frame.midY, accuracy: 0.5)
        XCTAssertEqual(before.rows[0].formulas[0].em, after.rows[0].formulas[0].em, accuracy: 0.5)
    }

    func testReducedMotionOnlyFades() {
        let (first, second) = (laidOut(proof), laidOut(proof, settled: true))
        let scene = MathBoardMotion(first, at: 0).advanced(to: second, at: 10).scene(at: 10.05, isReduced: true)
        XCTAssertEqual(scene.board, second)
        XCTAssertEqual(scene.board.rows.map(\.frame), second.rows.map(\.frame), "nothing glides")
        XCTAssertTrue(scene.isReduced)
    }

    // MARK: Speed

    func testABoardIsLaidOutAndPaintedInTime() {
        _ = laidOut(proof)
        let clock = ContinuousClock()
        let layout = clock.measure { for _ in 0..<20 { _ = laidOut(proof, settled: true) } } / 20
        let laid = laidOut(proof, settled: true)
        let scene = MathBoardScene.still(laid)
        let context = Pixels(1920, 1200) { $0.scaleBy(x: 2, y: 2) }.context
        let paint = clock.measure { for _ in 0..<20 { MathBoardPainter(theme: .light, scene: scene, cg: context).paint() } } / 20
        print("board: layout \(layout), paint \(paint)")
        #if DEBUG
        XCTAssertLessThan(layout, .milliseconds(20))
        XCTAssertLessThan(paint, .milliseconds(40))
        #else
        XCTAssertLessThan(layout, .milliseconds(4))
        XCTAssertLessThan(paint, .milliseconds(8))
        #endif
    }
}
