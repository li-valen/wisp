import WispCanvas
import XCTest
@testable import WispVisuals

final class StageLineTests: XCTestCase {
    private let everything = """
    @board grid "All of it" -4..4 -3..3 play
    @axis "time, s" "height, m"
    @put h 0.5 "h"
    @put f x^2-h "$f$" 0..2 dashed
    @put P 1,2 "P" coral
    @put c cos(t),sin(2t) 0..2pi faint
    @put r x^2/4+y^2=1 lilac
    @put F -y,x
    @put u arrow 2,1 "u"
    @put v arrow P u+2*u
    @put l line 0,0 P 3,h
    @put p path 0,0 1,1 2,0
    @put g polygon 0,0 1,0 1,1 "area 1"
    @put b blob 0,0 1,0 1,1 0,1 sage dashed
    @put o circle P 2
    @put w angle 1,0 0,0 0,1
    @put a area f 0..2
    @put d area f x 0..1 apricot
    @put s bars f 0..2 8 left
    @put n text 1,2 "some words"
    @put T matrix 2,1 0,1
    @put L span T(u)
    @put k stamp sun 1,2 h
    @move trace f c slow
    @move show P "here it is"
    @move slide u 0,0 fast with
    @move turn g b 90 P
    @move flip g 0,0 1,1
    @move run h 2
    @move apply T
    @move morph b from g
    """

    func testReadsEveryLineAndWritesItBack() throws {
        let stage = try stage(everything)
        XCTAssertEqual(stage.things.count, 21)
        XCTAssertEqual(stage.steps.count, StageLimits.steps)
        XCTAssertEqual(Reel(stage).problems, [])
        let again = try WispVisualsTests.stage(StageText.lines(of: stage).joined(separator: "\n"))
        XCTAssertEqual(again, stage)
        XCTAssertEqual(StageText.lines(of: again), StageText.lines(of: stage))
    }

    func testTheResultDoesNotDependOnWhereTheAnswerIsCut() {
        let answer = "Look here.\n  " + everything.replacingOccurrences(of: "\n@move", with: "\nWords, and more.\r\n@move") + "\n@node a \"x\"\n@math \"a = b\"\nThe end."
        let whole = visual(answer)
        XCTAssertEqual(whole.unread.count, 2, "a node and a line of math have no place on a stage")
        for size in [1, 2, 3, 7, 50] {
            var splitter = VisualSplitter()
            var live = LiveVisual()
            var rest = answer.unicodeScalars[...]
            while !rest.isEmpty {
                live = splitter.feed(String(String.UnicodeScalarView(rest.prefix(size)))).reduce(live) { $0.applying($1) }
                rest = rest.dropFirst(size)
            }
            XCTAssertEqual(splitter.finish().reduce(live) { $0.applying($1) }.finished(), whole, "in pieces of \(size)")
        }
    }

    func testNeverSpeaksALineAboutAStage() {
        var splitter = VisualSplitter()
        let pieces = splitter.feed("One.\n@put f x^\n@move dance f\n@put\nTwo. @ three\n") + splitter.finish()
        let words = pieces.compactMap { if case let .speech(text) = $0 { return text } else { return nil } }.joined()
        XCTAssertEqual(words, "One.\nTwo. @ three\n")
        XCTAssertEqual(pieces.filter { if case .unread = $0 { return true } else { return false } }.count, 3)
    }

    func testForgivesWhatIsClear() throws {
        let pairs = [
            ("@put f x^2 - 1", "@put f x^2-1"), ("@put f \"x^2 - 1\"", "@put f x^2-1"), ("@put f y=x^2", "@put f x^2"), ("@put f f(x)=x^2", "@put f x^2"),
            ("@put h h=2", "@put h 2"), ("@put P 1 2 \"P\"", "@put P 1,2 \"P\""), ("@put P dot (1), 2", "@put P (1),2"), ("@put f curve x^2", "@put f x^2"),
            ("@put T matrix 1 2 3 4", "@put T matrix 1,2 3,4"), ("@put l line 0 0 1 -1", "@put l line 0,0 1,-1"), ("@put f x 0...2", "@put f x 0..2"),
            ("@put P \"P\" 1,2 coral", "@put P 1,2 \"P\" coral"),
        ]
        for (written, meant) in pairs { XCTAssertEqual(try StageLine.command(in: written), try StageLine.command(in: meant), written) }
        XCTAssertEqual(try StageLine.command(in: "@move run h from 2 to 0.1"), try StageLine.command(in: "@move run h 2"))
        XCTAssertEqual(try StageLine.command(in: "@move turn s by 90 around P"), try StageLine.command(in: "@move turn s 90 P"))
    }

    func testSaysWhyALineIsLeftOut() {
        for line in [
            "@put", "@put 1 2", "@put f", "@put x 3", "@put pi 3", "@put sin 3", "@put a circle 0,0", "@put a polygon 0,0 1,1", "@put a matrix 1,2", "@put a line 1,2,3 0,0",
            "@put a area f", "@put P 1,2 \"a\" \"b\"", "@put P 1,2 \"a", "@move", "@move turn s", "@move slide P", "@move wobble f", "@move run 3 h", "@move flip s",
        ] {
            XCTAssertThrowsError(try StageLine.command(in: line), line) { XCTAssertFalse($0.localizedDescription.isEmpty) }
        }
    }

    /// The commands of Wisp's splitter, those of the marks on a screen that are about to come, and what stands behind "@do" in the
    /// instructions for the hands.
    func testNoOtherLineHasTheseNames() {
        let drawing = "point circle box arrow underline step board node edge group focus clear col item bar dot axis math obj map commute matrix vector text code pen marker"
        let acting = "do click double right type key open focus menu scroll drag wait done"
        let known = Set((drawing + " " + acting).split(separator: " ").map(String.init))
        XCTAssertTrue(StageLineName.all.isDisjoint(with: known))
        XCTAssertFalse(StageLineName.all.contains { $0.hasPrefix("do") }, "a line that begins with @do is one that acts")
        let kinds = BoardKind.allCases.map(\.rawValue) + MathBoardKind.allCases.map(\.rawValue)
        XCTAssertTrue(Set(StageKind.allCases.map(\.rawValue)).isDisjoint(with: kinds))
    }

    /// Nothing that acts on the Mac is ever taken for a movement.
    func testALineThatActsIsNotOurs() {
        for line in ["@do7k click 640 312", "@do turn s 90"] {
            XCTAssertFalse(StageLine.isStage(line), line)
            XCTAssertEqual(visual("@board plot \"A\" 0..1 0..1\n@put f x\n" + line).stage?.steps, [])
        }
    }

    /// A whole letter can stand in one line.
    func testALongTextArrivesWhole() {
        let letter = String(repeating: "Friday works. ", count: 60)
        let answer = "@board text \"To Anna\"\n" + (0 ..< 12).map { "@text \"\(letter)\($0)\"" }.joined(separator: "\n") + "\n@code \"" + String(repeating: "x", count: 6000) + "\"\nYes to Friday."
        var splitter = ReplySplitter()
        let expected = (splitter.feed(answer) + splitter.finish()).reduce(LiveBoard()) { $0.applying($1) }
        XCTAssertEqual(visual(answer).sheet, expected)
        XCTAssertEqual(expected.math.page.lines.count, 13)
    }

    func testOtherBoardsStillWork() {
        let live = visual("@board plot \"A\"\n@put f x\n@board flow \"B\"\n@node a \"Start\" start\n@focus a")
        XCTAssertNil(live.stage)
        XCTAssertEqual(live.sheet.ink.nodes.map(\.id), ["a"])
        XCTAssertEqual(visual("@board math \"M\"\n@math \"x = 1\"").sheet.math.lines.count, 1)
        XCTAssertNil(visual("@board plot \"A\"\n@put f x\n@clear").stage)
    }

    func testTellsClaudeAboutLinesForOtherBoards() {
        XCTAssertEqual(visual("@board plot \"A\" 0..1 0..1\n@put f x\n@bar \"a\" 3\n@math \"x\"").unread.count, 2)
        XCTAssertEqual(visual("@board plot \"A\" 0..1 0..1\n@put f x\n@circle 1 2 3 4 \"here\"").unread.count, 0)
    }

    func testTheVoicePointsAtOneThingAfterTheOther() throws {
        let stage = try stage("@board plot \"A\" 0..1 0..1\n@put f x\n@put g 1-x\nFirst this.\n@focus f\nThen that.\n@focus g")
        let voice = VoicePlace.start.after("first, THIS")
        XCTAssertNil(stage.focused(at: .start))
        XCTAssertEqual(stage.focused(at: voice), "f")
        XCTAssertEqual(stage.focused(at: .end), "g")
    }

    func testAStageGetsItsFrameOnceAndKeepsIt() throws {
        var splitter = VisualSplitter()
        let open = splitter.feed("@board plot \"A\"\n@put P 1,2\n").reduce(LiveVisual()) { $0.applying($1) }
        XCTAssertNil(open.stage?.view, "the picture may still grow")
        let framed = splitter.feed("Look.\n").reduce(open) { $0.applying($1) }
        let view = try XCTUnwrap(framed.stage?.view)
        let later = splitter.feed("@put Q 100,200\n").reduce(framed) { $0.applying($1) }
        XCTAssertEqual(later.finished().stage?.view, view)
    }

    func testThingsKeepTheirColorsWhenOthersGo() throws {
        let before = try stage("@board grid \"A\"\n@put u arrow 1,0\n@put v arrow 0,1\n@put w arrow 1,1")
        XCTAssertEqual(before.things.map(\.tint), [.coral, .sage, .lilac])
        let after = before.applying(.remove(id: "u")).applying(try StageLine.command(in: "@put v arrow 0,2"))
        XCTAssertEqual(after.things.map(\.tint), [.sage, .lilac])
    }

    /// The shelf keeps the lines, so they have to make the same picture, colors included.
    func testABoardFromTheShelfHasItsOldColors() throws {
        let before = try stage("@board grid \"A\" -2..2 -2..2\n@put u arrow 1,0\n@put v arrow 0,1\n@put w arrow 1,1 dashed\n@put s polygon 0,0 1,0 1,1").applying(.remove(id: "u"))
        let lines = StageText.lines(of: before)
        let again = try stage(lines.joined(separator: "\n"))
        XCTAssertEqual(again.things.map(\.tint), before.things.map(\.tint))
        XCTAssertEqual(again.things.map(\.look.isDashed), before.things.map(\.look.isDashed))
        XCTAssertEqual(StageText.lines(of: again), lines)
        XCTAssertFalse(lines[3].contains("lilac") && lines[2].contains("sage") && lines[4].contains("apricot"), "only where it is needed: \(lines)")
    }

    /// Claude wrote sine without a color and cosine in coral, and both were coral.
    func testAColorGoesToWhoeverAsksForItByName() throws {
        let board = "@board plot \"Waves\" -6..6 -2..2\n", sine = "@put s sin(x) \"sin\"\n", cosine = "@put c cos(x) \"cos\" coral\n"
        for (answer, tints) in [
            (board + sine + cosine, [Tint.sage, .coral]), (board + cosine + sine, [.coral, .sage]), (board + sine + "@put t 2x\n" + cosine, [.lilac, .sage, .coral]),
            // It was talked about already, so it keeps its color, and nothing on the paper changes. The other one gets one of its own.
            (board + sine + "This is sine.\n" + cosine, [.coral, .sage]),
            // Dots and lines have the color of ink, unless they ask for one.
            (board + "@put P 1,1\n" + sine + "@put Q 2,1 coral\n", [.ink, .coral, .coral]),
        ] {
            let stage = try stage(answer), lines = StageText.lines(of: stage)
            XCTAssertEqual(stage.things.map(\.tint), tints, answer)
            XCTAssertEqual(try WispVisualsTests.stage(lines.joined(separator: "\n")).things.map(\.tint), tints, "and from the shelf: \(lines)")
        }
    }

    /// Sine and the seventh degree were the same dark red, and these are the two that the sentence compares.
    func testNoCurveGetsTheColorOfOneThatWasTalkedAbout() throws {
        let stage = try stage("""
        @board plot "Taylor polynomials of sine" -7..7 -3..3
        @put s sin(x) "sine"
        @put a x "degree 1" faint
        The straight line only matches sine close to zero.
        @put b x-x^3/6 "degree 3" apricot
        Subtracting a cubic term bends it to follow the first hump.
        @put d x-x^3/6+x^5/120-x^7/5040 "degree 7" coral
        By degree seven, it follows nearly half a wave each side.
        """)
        let colors = Dictionary(uniqueKeysWithValues: stage.things.map { ($0.id, $0.tint) })
        XCTAssertEqual(colors["s"], .coral, "nothing on the board changes")
        XCTAssertNotEqual(colors["d"], .coral)
        XCTAssertEqual(Set(stage.things.map(\.tint)).count, 4)
        XCTAssertEqual(try WispVisualsTests.stage(StageText.lines(of: stage).joined(separator: "\n")).things.map(\.tint), stage.things.map(\.tint))
    }

    /// There are four markers. The fifth curve shares one with a faint line or a dashed one, which still looks like another.
    func testTheFifthCurveLooksLikeNoOther() throws {
        for look in ["faint", "dashed"] {
            let stage = try stage("""
            @board plot "Taylor polynomials of sine" -7..7 -3..3
            @put s sin(x) "sine"
            @put a x "degree 1" \(look)
            The straight line only matches sine close to zero.
            @put b x-x^3/6 "degree 3" apricot
            @put c x-x^3/6+x^5/120 "degree 5" lilac
            Further out.
            @put d x-x^3/6+x^5/120-x^7/5040 "degree 7" coral
            Nearly half a wave.
            """)
            XCTAssertEqual(stage.things.map(\.tint), [.coral, .sage, .apricot, .lilac, .sage], look)
        }
    }

    /// What was asked for by name twice was meant.
    func testTwoThatAskForTheSameGetIt() throws {
        let stage = try stage("@board plot \"A\" -1..1 -1..1\n@put f x^2 coral\nA curve.\n@put a area f 0..1 coral\nAnd what is under it.\n")
        XCTAssertEqual(stage.things.map(\.tint), [.coral, .coral])
    }

    /// Whatever came in whatever order, was talked about in between and has gone since.
    func testColorsAlwaysComeBackFromTheShelf() throws {
        for seed in 0 ..< 1000 {
            var number = UInt64(seed) &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            func next(_ end: Int) -> Int {
                number = number &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return Int((number >> 33) % UInt64(end))
            }
            let shapes = ["sin(x)", "arrow 1,2", "1,1", "line 0,0 1,1", "polygon 0,0 1,0 1,1"], colors = ["", "", "", " coral", " sage", " lilac"]
            let lines = (0 ..< 3 + next(6)).map { "@put t\($0) \(shapes[next(5)])\(colors[next(6)])\n" + (next(3) == 0 ? "So.\n" : "") }
            let whole = try stage("@board grid \"A\" -2..2 -2..2\n" + lines.joined()), some = next(2) == 0 ? whole : whole.applying(.remove(id: "t\(next(3))"))
            XCTAssertEqual(try stage(StageText.lines(of: some).joined(separator: "\n")).things.map(\.tint), some.things.map(\.tint), lines.joined())
        }
    }

    func testALaterAnswerReplacesTheStepsAndNothingElse() throws {
        let first = try stage("@board plot \"A\" 0..1 0..1\n@put h 1\n@put f x\n@move run h 2\n@move trace f")
        let kept = first.expectingAnswer()
        XCTAssertEqual(kept.steps.count, 2)
        XCTAssertFalse(kept.hasNewSteps)
        let next = kept.taking(stepsFrom: [try StageLine.command(in: "@move show f"), try StageLine.command(in: "@put f x^2")])
        XCTAssertEqual(next.steps.map(\.motion), [.show(["f"])])
        XCTAssertEqual(next.things, first.things)
        XCTAssertTrue(next.hasNewSteps)
    }
}
