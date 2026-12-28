import CoreGraphics
import WispCanvas
import XCTest
@testable import WispVisuals

/// Lines that a real Claude has written, and what was meant by them. Before, the main thing was missing while the voice talked about it.
final class MeantLinesTests: XCTestCase {
    private func command(_ line: String) throws -> StageCommand { try StageLine.command(in: line) }

    func testWhatIsClearlyMeantIsRead() throws {
        for (written, meant) in [
            // Copied from the instructions, where it says what a line makes.
            ("@put a 1/n 1..20 dots \"1/n\"", "@put a 1/n 1..20 \"1/n\""), ("@put f x^2 curve coral", "@put f x^2 coral"), ("@put P 1,2 dot", "@put P 1,2"),
            ("@put a 1/n 1..20 (dots) sage", "@put a 1/n 1..20 sage"), ("@put c cos(t),sin(t) 0..2pi path", "@put c cos(t),sin(t) 0..2pi"),
            ("@put h 2 number \"h\"", "@put h 2 \"h\""), ("@put a sin(x) \"wave one\" sage, dashed", "@put a sin(x) \"wave one\" sage dashed"),
            ("@put s segment C P dashed", "@put s line C P dashed"), ("@put s triangle(A,B,C)", "@put s polygon A B C"),
            ("@put tri polygon(h,0,1.5+h,0,1.5+h,2.5) coral", "@put tri polygon h,0 1.5+h,0 1.5+h,2.5 coral"), ("@put l line(1.5,0,1.5,2.5)", "@put l line 1.5,0 1.5,2.5"),
            ("@put q polygon(A,B,C,D)", "@put q polygon A B C D"), ("@put a area(f,g,0,2)", "@put a area f g 0..2"),
            ("@put t1 polygon(A,B,C) sage", "@put t1 polygon A B C sage"), ("@put t1 polygon(A, B, C)", "@put t1 polygon A B C"),
            ("@put l line((0,3),(7,3))", "@put l line 0,3 7,3"), ("@put l line (0,3) (7,3)", "@put l line 0,3 7,3"), ("@put c circle((0,0),2)", "@put c circle 0,0 2"),
            ("@put c circle(A,2)", "@put c circle A 2"), ("@put P (1,2)", "@put P 1,2"),
            ("@put S polygon (0,0),(7,0),(7,7),(0,7) faint", "@put S polygon 0,0 7,0 7,7 0,7 faint"), ("@put S polygon A,B,C", "@put S polygon A B C"), ("@put T matrix((2,1),(0,1))", "@put T matrix 2,1 0,1"),
            ("@put a area f -1 1 \"about 68%\"", "@put a area f -1..1 \"about 68%\""), ("@put a area f g 0 2 faint", "@put a area f g 0..2 faint"),
            ("@put b bars f 0 2 8 left", "@put b bars f 0..2 8 left"),
        ] {
            XCTAssertEqual(try command(written), try command(meant), written)
        }
        XCTAssertEqual(try command("@put f (x+1)*(x-1)"), try command("@put f (x+1)*(x-1)"))
        guard case let .put(thing) = try command("@put f (x+1)*(x-1)"), case let .formula(formula, nil) = thing.shape else { return XCTFail("a product of two brackets") }
        XCTAssertEqual(formula.source, "(x+1)*(x-1)")
    }

    /// The ceiling that the voice talks about, and not the words "supremum = 1" under the plot. It moves with the number that it is made of.
    func testADashedNumberIsALineAcrossTheBoard() throws {
        let stage = try stage("@board plot \"One over n\" 0..20 0..1.2 play\n@put a 1/n 1..20\n@put L 1 \"supremum\" dashed\n@put h 0.1 \"height\"\n@put c h \"your target\" dashed sage\nSo.\n@move run h 0.5\nDown.\n")
        let reel = Reel(stage)
        XCTAssertEqual(reel.problems, [])
        func height(_ id: String, at time: Double) -> Double? {
            guard case let .contour(line)? = reel.frame(at: time).figure(id)?.form else { return nil }
            return -line.value(at: Spot(3, 0))
        }
        XCTAssertEqual(height("L", at: reel.length), 1)
        XCTAssertEqual(try XCTUnwrap(height("c", at: 0)), 0.5, accuracy: 0.01)
        XCTAssertEqual(try XCTUnwrap(height("c", at: reel.length)), 0.1, accuracy: 1e-9)
        guard case .number? = reel.still.figure("h")?.form else { return XCTFail("any other is a number") }
        XCTAssertEqual(try WispVisualsTests.stage(StageText.lines(of: stage).joined(separator: "\n")).things, stage.things)
    }

    /// The sine was missing in the picture that shows where it comes from: t was the angle already.
    func testAnotherLetterRunsAlongAPath() throws {
        let reel = try reel("@board plot \"Height becomes a wave\" -3..7 -2..2 play\n@put t 2pi \"angle\"\n@put w u,sin(u) 0..t \"sine\" sage\n@put q u^2 0..2\nGo.\n@move run t 0\nSo.\n")
        guard case let .trail(whole)? = reel.still.figure("w")?.form, case let .graph(graph)? = reel.still.figure("q")?.form else { return XCTFail("no path") }
        assertEqual(whole.spot(at: .pi / 2), Spot(.pi / 2, 1))
        XCTAssertEqual(graph.height(at: 2), 4)
        XCTAssertNotEqual(Reel(try stage("@board plot \"A\" -3..3 -3..3\n@put w u,sin(v) 0..2\nSo.\n")).problems, [], "two of them are a mistake")
    }

    // MARK: - Names that formulas need

    private static let area = """
    @board plot "Area" -0.5..3 -0.5..5
    @put f x^2 "f"
    @put A area f 0..1.5 sage
    @put S area f 1.5..1.7 coral
    @put l line 1.5,0 1.5,f(1.5)
    @put x text 2,-0.4 "x"
    Nudge x forward and you add a thin strip.
    @focus x
    """

    /// One text at an axis, and the curve, both areas and the line were gone.
    func testATextCalledXLeavesXToTheFormulas() throws {
        let stage = try stage(Self.area), reel = Reel(stage)
        XCTAssertEqual(reel.problems, [])
        XCTAssertEqual(stage.things.count, 5)
        XCTAssertEqual(stage.things.last?.label, "x")
        XCTAssertEqual(stage.focused(at: .end), stage.things.last?.id)
        XCTAssertEqual(try WispVisualsTests.stage(StageText.lines(of: stage).joined(separator: "\n") + "\n").things, stage.things)
        XCTAssertFalse(try WispVisualsTests.stage(Self.area + "\n@put x gone\n").things.contains { $0.label == "x" })
    }

    func testTheSameForTAndForPlacesAndCurves() throws {
        for line in ["@put t text 1,1 \"t\"", "@put y arrow 0,0 0,2 \"y\"", "@put x 2,0 \"x\"", "@put y 2*x"] {
            let stage = try stage("@board plot \"A\" -3..3 -3..3\n@put c cos(t),sin(t)\n@put f sin(x)\n\(line)\nSo.\n@move show \(line.split(separator: " ")[1])\nAnd.\n")
            XCTAssertEqual(Reel(stage).problems, [], line)
            XCTAssertEqual(stage.things.count, 3, line)
        }
        XCTAssertThrowsError(try command("@put x 3"), "a number is there for formulas, so Claude hears of it")
        XCTAssertEqual(try command("@put t 3"), .put(Thing(id: "t", shape: .formula(try Formula("3"), over: nil))))
    }

    // MARK: - Movements

    /// A lever stood still for fourteen seconds.
    func testSeveralMovementsOnOneLineBeginTogether() throws {
        let lever = "@board sketch \"A lever\" -4..4 -2..2 play\n@put bar line -3,0 3,0\n@put load circle -3,0.4 0.4\n@put push arrow 3,1.5 3,0.2\nPush down here.\n"
        let stage = try stage(lever + "@move turn bar 14 0,0, turn load 14 0,0, slide push 0,-1\nAnd the other end goes up.\n")
        XCTAssertEqual(stage.steps.map(\.motion.targets), [["bar"], ["load"], ["push"]])
        XCTAssertEqual(stage.steps.map(\.isTogether), [false, true, true])
        let reel = Reel(stage)
        XCTAssertEqual(reel.problems, [])
        XCTAssertEqual(Set(reel.beats.map(\.start)).count, 1)
        XCTAssertEqual(try WispVisualsTests.stage(lever + "@move turn bar 14 0,0\nSo.\n").steps.count, 1)
        XCTAssertEqual(try WispVisualsTests.stage(lever + "@move show bar, trace load \"both\"\nSo.\n").steps.map(\.caption), ["", "both"])
    }

    /// "From four to the left" was taken as the place of its middle, and the triangle flew in from outside the picture. In another answer it was the place
    /// of the first corner.
    func testAShapeSlidesFromSoFarAway() throws {
        func start(_ line: String) throws -> Spot? {
            let reel = try reel("@board sketch \"A\" -6..6 -4..4 play\n@put A 1,1\n@put tri polygon 1,1 3,1 1,4\n@put P 2,2\nLook.\n@move slide \(line)\nSo.\n")
            let id = line.split(separator: " ")[0]
            return reel.frame(at: 0.0001).figure(String(id))?.form.place
        }
        let middle = Spot(5.0 / 3, 2)
        assertEqual(try start("tri -4,0"), Spot(middle.x - 4, middle.y), accuracy: 0.01)
        assertEqual(try start("tri 0,0"), Spot(middle.x - 1, middle.y - 1), accuracy: 0.01, "nobody means that it stays, so that is its first corner")
        assertEqual(try start("tri 4,1"), Spot(middle.x + 3, middle.y), accuracy: 0.01, "four and one away it would be outside of the picture")
        assertEqual(try start("tri -9,0"), Spot(middle.x - 9, middle.y), accuracy: 0.01, "it comes in from outside, whatever was meant")
        assertEqual(try start("tri A"), Spot(1, 1), accuracy: 0.01, "a name is a place")
        assertEqual(try start("P -4,0"), Spot(-4, 0), accuracy: 0.01, "a dot has a place of its own")
    }
}
