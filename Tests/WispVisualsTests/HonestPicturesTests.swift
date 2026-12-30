import CoreGraphics
import WispCanvas
import XCTest
@testable import WispVisuals

/// What is on the paper is true, and whatever is missing is said.
final class HonestPicturesTests: XCTestCase {
    private func form(_ id: String, _ lines: String, _ board: String = "plot \"A\" -3..3 -3..3") throws -> StageForm {
        try XCTUnwrap(try reel("@board \(board)\n" + lines).still.figure(id)?.form, id)
    }

    // MARK: - Formulas on a board

    func testALevelPieceOfACurve() throws {
        for line in ["@put f 1 -2..1", "@put f y=1 -2..1", "@put h 1\n@put f h -2..1"] {
            guard case let .graph(graph) = try form("f", line) else { return XCTFail(line) }
            XCTAssertEqual([graph.from, graph.to], [-2, 1], line)
            XCTAssertEqual(graph.height(at: 0), 1, line)
        }
        guard case .number = try form("f", "@put f 1") else { return XCTFail("a number stays one") }
        XCTAssertEqual(try stage("@board plot \"A\" 0..1 0..1\n@put f 1 0..1").things[0].tint, .coral, "it is a curve, and has its color")
    }

    func testCurvesAddUp() throws {
        let lines = "@put f sin(x)\n@put g x/2\n"
        let one: Double = sin(1), two: Double = sin(2)
        let sums: [(String, Double)] = [("f+g", one + 0.5), ("2f", 2 * one), ("f*g", one / 2), ("f-1", one - 1), ("x*f", one), ("f(2)+g", two + 0.5)]
        for (formula, height) in sums {
            guard case let .graph(graph) = try form("h", lines + "@put h " + formula) else { return XCTFail(formula) }
            XCTAssertEqual(graph.height(at: 1), height, accuracy: 1e-12, formula)
        }
        guard case let .number(slope) = try form("m", lines + "@put h f+g\n@put m h'(0)") else { return XCTFail("no slope") }
        XCTAssertEqual(slope, 1.5, accuracy: 1e-12)
        guard case let .area(top, _) = try form("a", lines + "@put a area f+g 0..1") else { return XCTFail("no area") }
        XCTAssertEqual(top.height(at: 1), sin(1) + 0.5, accuracy: 1e-12)
    }

    // MARK: - What cannot be shown

    func testSaysWhatHasNothingToShow() throws {
        let cases = [
            ("@put f abs(x)\n@put m f'(0) \"slope\"\n@put t f(0)+f'(0)*x", ["m", "t"]), ("@put n 5000 \"n\"\n@put s sum(k,1,n,1/k) \"sum\"", ["s"]), ("@put n 5000\n@put b bars x^2 0..2 n", ["b"]),
            ("@put q 1/0 \"q\"", ["q"]), ("@put P 1/0,2", ["P"]), ("@put f sqrt(-1-x^2)", ["f"]), ("@put s sum(k,1,n,1/k) 1..3000", ["s"]), ("@put A 1e200,1", ["A"]),
        ]
        for (lines, lost) in cases {
            let reel = Reel(try stage("@board plot \"A\" -3..3 -3..3\n" + lines))
            XCTAssertEqual(reel.problems.map(\.id), lost, lines)
            for id in lost { XCTAssertNil(reel.still.figure(id), "\(id) in \(lines)") }
            let words = StageScene(reel, painters: []).still.flatMap(\.marks).filter(\.isWords)
            XCTAssertTrue(words.isEmpty || lines.contains("@put n"), lines)
        }
        // On the way to twenty it is too much, and Claude hears of that as well.
        let running = Reel(try stage("@board plot \"A\" 0..1 0..1\n@put n 20 \"n\"\n@put s sum(k,1,n,1/k) \"sum\"\n@move run n 4000"))
        XCTAssertEqual(running.problems.map(\.id), ["s"])
        XCTAssertNotNil(running.still.figure("s"))
    }

    func testAnUnreadRangeIsReported() throws {
        let odd = visual("@board plot \"Cost\" 0..100 0..1e31\n@put f 40*x")
        XCTAssertEqual(odd.unread.map(\.line), ["0..1e31"])
        XCTAssertEqual(odd.stage?.view?.x, 0 ... 100, "the good one beside it is used")
        let large = try stage("@board plot \"Cost\" 0..100 0..5000000\n@put c 1000000+40000*x\n@put r 65000*x")
        XCTAssertEqual(large.view, StageView(x: 0 ... 100, y: 0 ... 5e6))
        XCTAssertEqual(try stage("@board plot \"Far\" 1e6..1000002 0..5\n@put f x-1e6").view?.x, 1e6 ... 1_000_002)
    }

    // MARK: - Numbers of every size

    /// No ordinary number brings the app down, however large or small, and nothing takes long.
    func testAnyNumberCanBeOnABoard() throws {
        let sizes = [1e-300, 1e-12, 1e-7, 1, 3e6, 7.8e9, 1e12, 1e13, 1e25, 1e200].flatMap { [$0, -$0] }
        for size in sizes {
            for kind in ["plot", "grid", "sketch"] {
                for lines in [
                    "@put a 1950,\(size)\n@put b 2020,\(size * 3)", "@put f \(size)+\(size)*x 0..40", "@put A 0,0\n@put B \(size),1\n@put l line A B\n@put v arrow A B\n@put p path A B 1,1",
                    "@put q blob 0,0 \(size),1 3,3", "@put c circle 0,0 \(size)", "@put s stamp box \(size),0 \(size)", "@put T text \(size),\(size) \"far\"", "@put u arrow \(size),1\n@put M matrix \(size),0 0,1",
                ] {
                    let start = ContinuousClock.now
                    let scene = StageScene(Reel(try XCTUnwrap(visual("@board \(kind) \"A\"\n" + lines).stage)), painters: [])
                    let marks = scene.still.flatMap(\.marks)
                    XCTAssertTrue(marks.map(\.bounds).filter { !$0.isNull }.allSatisfy { $0.minX.isFinite && $0.width.isFinite && $0.width < 5000 }, "\(kind) \(lines)")
                    XCTAssertLessThan(start.duration(to: .now), .milliseconds(900), "\(kind) \(lines)")
                }
            }
        }
    }

    // MARK: - The view

    func testACurveIsSeenAroundTheOrigin() throws {
        let view = try XCTUnwrap(stage("@board plot \"A\"\n@put f x^2\n@put P 2,4 \"P\"").view)
        XCTAssertTrue(view.x.contains(-2) && view.x.contains(3) && view.y.contains(0))
        let wide = try XCTUnwrap(stage("@board plot \"A\" 0..40\n@put f 5000000+100000*x").view)
        XCTAssertEqual(wide.x, 0 ... 40)
        XCTAssertTrue(wide.y.contains(9e6) && wide.y.upperBound < 1.1e7)
    }

    func testACurveThatAMatrixMovesStaysOnThePaper() throws {
        for (matrix, tip) in [("0,-1 1,0", Spot(-4, 2)), ("2,0 0,3", Spot(4, 12)), ("-1,0 0,-1", Spot(-2, -4))] {
            for kind in ["plot", "grid"] {
                let view = try XCTUnwrap(stage("@board \(kind) \"A\"\n@put f x^2 -2..2\n@put T matrix \(matrix)").view)
                XCTAssertTrue(view.x.contains(tip.x) && view.y.contains(tip.y), "\(kind) \(matrix): \(view)")
                XCTAssertTrue(view.x.contains(2) && view.y.contains(4), "where it was is seen as well")
            }
        }
        // What runs away does not decide.
        XCTAssertLessThan(try XCTUnwrap(stage("@board grid \"A\"\n@put f 1/x 0..1\n@put T matrix 0,-1 1,0").view).x.lowerBound, 0)
        XCTAssertGreaterThan(try XCTUnwrap(stage("@board grid \"A\"\n@put f 1/x 0..1\n@put T matrix 0,-1 1,0").view).x.lowerBound, -100)
    }

    /// The view is settled with the first words, and the step comes after them. What moves has to be on the paper all the same.
    func testWhatIsAboutToMoveHasRoom() throws {
        let stage = try stage("@board plot \"A\" play\n@put f sin(x)/x\n@put h 0.001 \"h\"\n@put P h,f(h)\nIt closes in.\n@move run h 3"), view = try XCTUnwrap(stage.view)
        let reel = Reel(stage)
        for part in [0.0, 0.3, 0.6, 1] {
            let place = try XCTUnwrap(reel.frame(at: reel.length * part).figure("P")?.form.place)
            XCTAssertTrue(view.x.contains(place.x) && view.y.contains(place.y), "\(place)")
        }
    }

    /// A sketch without ranges stands in the middle of its paper, and one drawing alone does not fill all of it.
    func testASketchIsComposed() throws {
        let one = StageScene(try reel("@board sketch \"One\"\n@put p stamp person 3,3 2 \"You\""), painters: [])
        XCTAssertLessThan(2 * one.room.scale.height, 160)
        let many = StageScene(try reel("@board sketch \"Many\"\n@put a stamp box 1,1 2 \"A\"\n@put b stamp box 9,1 2 \"B\"\n@put c stamp box 5,5 2 \"C\""), painters: [])
        let box = ["a", "b", "c"].compactMap { many.reel.still.figure($0) }.flatMap(many.inked).map(\.bounds).reduce(CGRect.null) { $0.union($1) }
        XCTAssertEqual(box.midX, many.room.area.midX, accuracy: 12)
        XCTAssertEqual(box.midY, many.room.area.midY, accuracy: 26, "with room for the names below")
    }
}
