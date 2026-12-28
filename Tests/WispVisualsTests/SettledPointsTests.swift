import CoreGraphics
import WispCanvas
import XCTest
@testable import WispVisuals

/// What was still open between the parts when they were joined.
final class SettledPointsTests: XCTestCase {
    private func number(_ id: String, in answer: String) throws -> Double {
        guard case let .number(value)? = try reel(answer).still.figure(id)?.form else { throw StageLineError("\(id) is no number") }
        return value
    }

    // MARK: - Something called e

    func testAnEpsilonMayBeCalledE() throws {
        XCTAssertEqual(try number("b", in: "@board plot \"A\" 0..3 0..4\n@put e 0.5 \"$\\\\varepsilon$\"\n@put d e/2\n@put b 2+d"), 2.25)
        let reel = try reel("@board plot \"A\" 0..3 0..4\n@put e 0.5 \"epsilon\"\n@put l y=2+e\n@put P 1,2+e\n@move run e 1")
        XCTAssertEqual(reel.movers, ["e", "l", "P"])
        assertEqual(reel.frame(at: 0).figure("P")?.form.place, Spot(1, 3))
    }

    /// The power of Euler's number stays what it is, in whichever order the two arrive. Everywhere else e is the thing.
    func testEulersNumberAndAnEpsilonOnOneBoard() throws {
        let boards = [
            "@put f e^x\n@put e 0.5 \"$\\\\varepsilon$\"\n@put d ln(1+e)\n@put E area 1+e 1-e -2..2", "@put e 0.5\n@put f e^x\n@put d ln(1+e)\n@put E area 1+e 1-e -2..2",
        ]
        for lines in boards {
            let reel = try reel("@board plot \"A\" -2..2 -1..5\n" + lines + "\n@put g e^(-x)\n@put s f'(1)\n@move run e 2")
            guard case let .graph(up)? = reel.still.figure("f")?.form, case let .graph(down)? = reel.still.figure("g")?.form,
                  case let .area(top, bottom?)? = reel.still.figure("E")?.form, case let .number(d)? = reel.still.figure("d")?.form, case let .number(slope)? = reel.still.figure("s")?.form
            else { return XCTFail(lines) }
            XCTAssertEqual(up.height(at: 1), M_E, accuracy: 1e-12)
            XCTAssertEqual(down.height(at: 1), 1 / M_E, accuracy: 1e-12)
            XCTAssertEqual([top.height(at: 0), bottom.height(at: 0)], [1.5, 0.5])
            XCTAssertEqual(d, log(1.5), accuracy: 1e-12)
            XCTAssertEqual(slope, M_E, accuracy: 1e-12)
            XCTAssertEqual(reel.movers, ["e", "d", "E"], "a power of Euler's number does not follow the epsilon")
        }
        XCTAssertEqual(try number("b", in: "@board plot \"A\" 0..3 0..4\n@put e 0.5\n@put b e^2"), 0.25)
        XCTAssertEqual(try Formula("2e").constant, 2 * M_E)
    }

    /// Where nobody can say which e is meant, the paper shows neither, and Claude hears of it.
    func testAnUnclearEpsilonIsLeftOut() throws {
        let board = "@board plot \"A\" 0..3 0..4\n"
        for (lines, lost, left) in [
            ("@put a ln(e)\n@put e 0.5\n@put b 1+e\n@put c 2", ["e", "b"], ["a", "c"]), ("@put e e^2\n@put a 1+e", ["e", "a"], []), ("@put h 2\n@put e 0.5\n@put a e^h", ["a"], ["h", "e"]),
        ] {
            let reel = Reel(try stage(board + lines))
            XCTAssertEqual(Set(reel.problems.map(\.id)), Set(lost), lines)
            XCTAssertEqual(reel.still.figures.map(\.id), left, lines)
        }
        // A curve that is called e has nothing to do with numbers.
        for shape in ["x^2/4+y^2=1", "x^2"] { XCTAssertEqual(try number("a", in: board + "@put e \(shape)\n@put a e^0+ln(e)"), 2, accuracy: 1e-9, shape) }
    }

    // MARK: - Numbers and words

    func testASmallNumberNeverLooksLikeNothing() {
        let numbers: [(Double, String)] = [
            (0.000123, "0.00012"), (0.00456789, "0.0046"), (-0.0000333333, "\u{2212}0.000033"), (0.01234567, "0.01"), (1.0 / 3, "0.33"), (0.0001, "0.0001"),
            (0, "0"), (1e-12, "0"), (2.718281828, "2.72"), (7, "7"),
        ]
        for (number, text) in numbers { XCTAssertEqual(StageNumber.text(number, decimals: StageNumber.decimals(for: number)), text) }
    }

    func testACaptionStaysOnOneLine() throws {
        let long = "the two points come closer and closer until the line only touches the curve, and $\\\\frac{a}{b}$ is its slope"
        for caption in ["Closer", long, String(repeating: "m", count: 90)] {
            let scene = StageScene(try reel("@board plot \"A\" 0..3 0..9\n@put h 1 \"h\"\n@put f x^2\n@put P h,f(h)\n@move run h 3 \"\(caption)\""), painters: [])
            let words = try XCTUnwrap(scene.caption(at: scene.length / 2).first)
            XCTAssertLessThan(words.bounds.height, 34, caption)
            if caption != "Closer", caption.contains(" ") { XCTAssertLessThanOrEqual(words.bounds.insetBy(dx: 3, dy: 3).maxX, scene.captionFrame.maxX) }
        }
    }

    func testKnowsWhatToDoWithAVideo() {
        XCTAssertEqual(MotionRequest("Make a silent video, please"), .silentVideo)
        XCTAssertEqual(MotionRequest("make a video without sound"), .silentVideo)
        XCTAssertEqual(MotionRequest("Can you stop the video"), .stopVideo)
        XCTAssertEqual(MotionRequest("Cancel the video."), .stopVideo)
        XCTAssertEqual(MotionRequest("make a video"), .video)
    }

    // MARK: - Notes on the screen

    /// They pass by an open board, wherever the answer is cut.
    func testANoteForTheScreenIsNoLineOfABoard() {
        let answer = "@board plot \"A\" 0..1 0..1\n@put f x\nLook here.\n@spotlight 10 20 300 40 \"This one\" s2\n@zoom 1 2\n@put g x^2\n"
        for size in [1, 3, 7, answer.count] {
            var splitter = VisualSplitter()
            let pieces = stride(from: 0, to: answer.count, by: size).flatMap { splitter.feed(String(answer.dropFirst($0).prefix(size))) } + splitter.finish()
            let notes = pieces.compactMap { piece in if case let .note(note) = piece { return note } else { return nil } }
            XCTAssertEqual(notes, [ScreenNote(.spotlight, CGRect(x: 10, y: 20, width: 300, height: 40), label: "This one", screen: 2)])
            let board = pieces.reduce(LiveVisual()) { $0.applying($1) }
            XCTAssertEqual(board.stage?.things.map(\.id), ["f", "g"])
            XCTAssertEqual(board.unread.map(\.line), ["@zoom 1 2"])
        }
    }

    // MARK: - What painters can say

    private struct Placing: StagePainter {
        func marks(_: Figure, _: Brush) -> [InkMark]? { nil }
        func labelPlaces(_ figure: Figure, _: Brush) -> [Spot]? { figure.id == "P" ? [Spot(2, 2), Spot(3, 3)] : nil }
        func hidesTrace(_ figure: Figure, during motion: Motion) -> Bool {
            if case .turn = motion { return figure.id == "q" }
            return false
        }
    }

    /// The first place that is free, exactly.
    func testAPainterCanPlaceAName() throws {
        for (other, spot) in [("", Spot(2, 2)), ("@put t text 2,2 \"taken already\"\n", Spot(3, 3))] {
            let scene = StageScene(try reel("@board sketch \"A\" 0..5 0..5\n\(other)@put P 1,1 \"name\""), painters: [Placing()])
            let frame = try XCTUnwrap(scene.frame(ofName: try XCTUnwrap(scene.reel.still.figure("P"))))
            let place = scene.room.point(spot)
            XCTAssertEqual(frame.midX, place.x, accuracy: 1e-6)
            XCTAssertEqual(frame.midY, place.y, accuracy: 1e-6)
        }
    }

    func testManyNumbersNeverLieOnThePicture() throws {
        let lines = "@board plot \"Bars\" 0..2 0..4\n@put n 40 \"bars\"\n@put s 2.5675 \"their area\"\n@put a 8/3 \"under the curve\"\n@put h 0.25 \"h\""
        let scene = StageScene(try reel(lines), painters: [])
        let rows = try ["n", "s", "a", "h"].map { try XCTUnwrap(scene.frame(ofName: try XCTUnwrap(scene.reel.still.figure($0)))) }
        XCTAssertTrue(rows.allSatisfy { !$0.intersects(scene.room.area) && CGRect(origin: .zero, size: scene.size).contains($0) }, "\(rows)")
        XCTAssertGreaterThan(rows[2].minX, 200, "to the right of the title")
        for (index, row) in rows.enumerated() { XCTAssertFalse(rows[..<index].contains { $0.intersects(row) }) }
    }

    func testANameKeepsOffADrawing() throws {
        let scene = StageScene(try reel("@board sketch \"A\" 0..10 0..6\n@put s stamp box 5,3 2\n@put P 3.9,3 \"a long name\""), painters: [])
        let drawing = scene.inked(try XCTUnwrap(scene.reel.still.figure("s"))).map(\.bounds).reduce(CGRect.null) { $0.union($1) }
        XCTAssertFalse(try XCTUnwrap(scene.frame(ofName: try XCTUnwrap(scene.reel.still.figure("P")))).intersects(drawing))
    }

    func testATraceThatWouldBeInTheWayIsLeftOut() throws {
        let board = "@board sketch \"A\" 0..5 0..5\n@put q polygon 0,0 2,0 2,2\n@put p polygon 3,3 4,3 4,4\n"
        let turned = StageScene(try reel(board + "@move turn q p 90"), painters: [Placing()])
        XCTAssertEqual(turned.traces.count, StageScene(turned.reel, painters: []).traces.count / 2)
        XCTAssertFalse(StageScene(try reel(board + "@move trace q"), painters: [Placing()]).traces.isEmpty)
    }

    func testARowOfDotsCanBeCircled() throws {
        let scene = StageScene(try reel("@board sketch \"A\" 0..5 0..5\n@put a 1/n 1..5"), painters: [])
        XCTAssertEqual(scene.parts.first?.text, "the dots a")
    }
}
