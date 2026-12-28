import CoreGraphics
import WispCanvas
import XCTest
@testable import WispVisuals

/// Names and numbers: how they are written, where they stand, and what becomes of them while things move.
final class NamesTests: XCTestCase {
    private func scene(_ answer: String) throws -> StageScene { StageScene(try reel(answer), painters: []) }

    // MARK: - How they are written

    func testMathIsSetAsMath() {
        for (label, text) in [
            ("u", "$u$"), ("e1", "$e_{1}$"), ("v'", "$v'$"), ("x^2", "$x^2$"), ("V/U", "$V/U$"), ("b-p", "$b-p$"), ("f(b)>0", "$f(b)>0$"), ("x+2", "$x+2$"), ("1/x", "$1/x$"), ("p=2", "$p=2$"),
            ("Tu", "Tu"), ("area 5", "area 5"), ("68%", "68%"), ("yes/no", "yes/no"), ("CO2", "CO2"), ("3D", "3D"), ("1/4", "1/4"), ("one way", "one way"),
        ] { XCTAssertEqual(StageLabel.text(label), text, label) }
        XCTAssertEqual(StageLabel.text("zw", among: ["z", "w"]), "$zw$")
        XCTAssertEqual(StageLabel.text("zw", among: ["z"]), "zw")
        XCTAssertEqual(StageLabel.text("no", among: ["n", "o", "no"]), "no")
    }

    /// An equals sign is only for what is equal.
    func testARoundedNumberIsOnlyAboutEqual() throws {
        for (formula, sign) in [("0.7", "="), ("40", "="), ("2.5675", "="), ("8/3", "\u{2248}"), ("sqrt(4.7)-2", "\u{2248}"), ("ln(10)", "\u{2248}"), ("1/4", "=")] {
            let value = try XCTUnwrap(try Formula(formula).constant)
            XCTAssertEqual(StageNumber.isExact(value, decimals: StageNumber.decimals(for: value)) ? "=" : "\u{2248}", sign, formula)
        }
        // Numbers that are to be compared have as many decimals as each other.
        let reel = try reel("@board plot \"A\" 0..1 0..1\n@put s 2.5675 \"sum\"\n@put a 8/3 \"area\"\n@put h 0.5 \"h\"\n@put n 40 \"n\"")
        XCTAssertEqual(["s", "a", "h", "n"].map { reel.still.figure($0)?.decimals }, [4, 4, 1, 0])
    }

    /// Three numbers that belong together stand together.
    func testARoundOfNumbersStaysTogether() throws {
        let scene = try scene("@board plot \"Thinner bars, truer area\" 0..2 0..4\n@put n 40 \"bars\"\n@put s 2.5675 \"their area\"\n@put a 8/3 \"under the curve\"")
        let rows = try ["n", "s", "a"].map { try XCTUnwrap(scene.frame(ofName: try XCTUnwrap(scene.reel.still.figure($0)))) }
        XCTAssertEqual(Set(rows.map { $0.midY.rounded() }).count, 1)
        XCTAssertTrue(rows.allSatisfy { scene.room.page.foot.insetBy(dx: -1, dy: -3).contains($0) }, "\(rows)")
    }

    // MARK: - When they come

    /// Ink comes with its line. Names and numbers come with the next words, when it is known what else is there, and then they stay.
    func testNamesComeWithTheNextWords() throws {
        func scene(_ answer: String) -> StageScene? {
            var splitter = VisualSplitter()
            return splitter.feed(answer).reduce(LiveVisual()) { $0.applying($1) }.stage.map { StageScene(Reel($0), painters: []) }
        }
        let lines = "@board plot \"A\" -3..3 -2..6\n@put f x^2 \"f\"\n@put h 0.5 \"h\"\n"
        let early = try XCTUnwrap(scene(lines))
        XCTAssertFalse(early.still.flatMap(\.marks).isEmpty)
        XCTAssertFalse(early.still.contains { $0.id.hasPrefix("@name") })
        XCTAssertFalse(early.reel.stage.isComplete)
        let complete = try XCTUnwrap(scene(lines + "Here it is.\n"))
        XCTAssertEqual(complete.still.map(\.id).filter { $0.hasPrefix("@name") }, ["@name f", "@name h"])
        XCTAssertNotEqual(early, complete, "or nobody would show them")
        let later = try XCTUnwrap(scene(lines + "Here it is.\n@put g -x \"g\"\n"))
        XCTAssertEqual(later.still.map(\.id).filter { $0.hasPrefix("@name") }, ["@name f", "@name h"])
        XCTAssertEqual(later.names.plan.frames["f"], complete.names.plan.frames["f"])
    }

    /// A line that comes later in the same round is known when the first name looks for its place.
    func testNoLineOfItsRoundRunsThroughAName() throws {
        let board = "@board plot \"A\" -3..3 -2..6\n@put f x^2 \"a long name\"\n@put g 2x+1 \"g\"\n@put l line 3,-2 -1,6 \"l\"\n@put k 4 -3..3 \"k\"\n@put P 1,1 \"P\""
        let scene = try scene(board), lines = InkMap(["f", "g", "l", "k", "P"].compactMap { scene.reel.still.figure($0) }.flatMap(scene.inked))
        for id in ["f", "g", "l", "k", "P"] {
            let frame = try XCTUnwrap(scene.names.plan.frames[id])
            XCTAssertLessThan(lines.length(in: frame.insetBy(dx: 1, dy: 3)), 3, id)
        }
    }

    // MARK: - While things move

    /// Two names that meet on the way do not lie on each other, and at the end all is as in the finished picture.
    func testNamesNeverMeetDuringAPlay() throws {
        let scene = try scene(#"""
        @board plot "Sine and cosine on the circle" -1.6..1.6 -1.3..1.3 play
        @put a 0.9 "\\theta"
        @put c circle 0,0 1 lilac
        @put P cos(a),sin(a) "P"
        @put r line 0,0 P
        @put s line cos(a),0 P "\\sin\\theta" sage
        @put k line 0,0 cos(a),0 "\\cos\\theta" coral
        @move run a 0
        """#)
        let numbers = scene.names.axisNumbers.map(\.bounds)
        for step in 0 ... 60 {
            let words = scene.moving(at: scene.length * Double(step) / 60).filter { $0.isWords && $0.opacity > 0.35 && !numbers.contains($0.bounds) }.map { $0.bounds.insetBy(dx: 5, dy: 7) }
            for (index, one) in words.enumerated() { XCTAssertFalse(words[..<index].contains { $0.intersects(one) }, "at \(step)") }
        }
        XCTAssertEqual(scene.moving(at: scene.length).filter(\.isWords).count, scene.still.flatMap(\.marks).filter(\.isWords).count)
    }

    /// Whatever does not move is worked out once. Four equations with names cost nothing while a number runs beside them.
    func testStillNamesCostNothing() throws {
        final class Count: @unchecked Sendable { var asked = 0 }
        struct Counting: StagePainter {
            let count: Count
            func marks(_: Figure, _: Brush) -> [InkMark]? { nil }
            func labelSpots(_ figure: Figure, _: Brush) -> [Spot]? {
                if case .contour = figure.form { count.asked += 1 }
                return nil
            }
        }
        let count = Count()
        let lines = (1 ... 4).map { "@put q\($0) x^2+y^2=\($0) \"q\"" }.joined(separator: "\n")
        let scene = StageScene(try reel("@board plot \"A\" -3..3 -2..2\n\(lines)\n@put h 1 \"h\"\n@move run h 3"), painters: [Counting(count: count)])
        scene.getReady()
        let before = count.asked
        for step in 0 ..< 30 { _ = scene.moving(at: scene.length * Double(step) / 30) }
        XCTAssertEqual(count.asked, before)
    }

    // MARK: - Layers

    /// Dots are what everything is about, so nothing lies on them, in whatever order the lines came.
    func testDotsLieOnTop() throws {
        let scene = try scene("@board plot \"A\" -3..3 -2..6\n@put P 1,1 \"P\"\n@put l line P 2,4\n@put s polygon 0,0 2,0 2,2\n@put a area x^2 0..1")
        XCTAssertEqual(scene.still.map(\.id).filter { !$0.hasPrefix("@") }, ["a", "s", "l", "P"])
    }

    // MARK: - What was done

    /// After a third of a turn a triangle looks as it did before. An arc with its angle says that it was turned.
    func testATurnAndAFlipLeaveASign() throws {
        let shape = "@board sketch \"A\" -3..3 -2..2 play\n@put s polygon 0,1.5 -1.3,-0.75 1.3,-0.75 lilac\n"
        func marks(_ steps: String) throws -> (lines: Int, words: Int) {
            let still = try scene(shape + steps).still
            return (still[0].marks.count, still.first { $0.id == "@numbers" }?.marks.count ?? 0)
        }
        XCTAssertTrue(try marks("") == (0, 0))
        XCTAssertTrue(try marks("@move turn s 120") == (3, 1), "an arc, its head and the angle")
        XCTAssertGreaterThan(try marks("@move flip s 0,0 0,1").lines, 5, "a dashed line")
        XCTAssertTrue(try marks("@put m line 0,-2 0,2 dashed\n@move flip s 0,0 0,1") == (0, 0), "that line is there already")
    }
}
