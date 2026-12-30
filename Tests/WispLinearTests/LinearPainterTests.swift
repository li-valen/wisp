import CoreGraphics
import WispCanvas
import WispVisuals
import XCTest
@testable import WispLinear

final class LinearPainterTests: XCTestCase {
    /// A dashed arrow that goes far beyond the paper has dashes only where it is seen.
    func testADashedArrowThatLeavesThePaperIsQuick() throws {
        var splitter = VisualSplitter()
        let visual = (splitter.feed("@board grid \"A\" 0..1e-6 0..1e-6\n@put a arrow 0,0 5,5 dashed\n") + splitter.finish()).reduce(LiveVisual()) { $0.applying($1) }.finished()
        let start = ContinuousClock.now, scene = StageScene(Reel(try XCTUnwrap(visual.stage)), painters: [LinearPainter()])
        XCTAssertLessThan(scene.still.first { $0.id == "a" }?.marks.count ?? .max, 200)
        XCTAssertLessThan(start.duration(to: .now), .seconds(1))
    }

    private let board = """
    @board grid "All of it" -3..4 -2..3
    @put s polygon 0,0 1,0 1,1 0,1
    @put u arrow 1,0 "u"
    @put v arrow -1,2 "v"
    @put w arrow 1,1 2,2 "w" dashed
    @put L span 1,2 "L"
    @put T matrix 1,1 0,1
    @move apply T
    """

    func testLeavesWhatItDoesNotKnowToThePlainPainter() throws {
        let stage = Stage(kind: .sketch).applying(.board(kind: .sketch, title: "Empty"))
        XCTAssertTrue(StageScene(Reel(stage), theme: .light, painters: [LinearPainter()]).marks(at: 0).isEmpty)
        let scene = try scene("@board sketch \"A\" -3..3 -2..2\n@put P 1,1\n@put h stamp house 0,0 1\n@put c circle 0,0 1")
        for figure in scene.reel.still.figures { XCTAssertNil(LinearPainter().marks(figure, scene.brush), figure.id) }
        XCTAssertNil(LinearPainter().ground(scene.reel.still, scene.brush))
    }

    /// It stands in front of painters that draw every shape and every stamp, so it must take nothing of theirs.
    func testTheWrittenPainterTakesOnlyItsOwn() throws {
        let scene = try scene(board + "\n@put h stamp house 0,0 1\n@put d stamp d4 1,1 2\n@put P 1,1\n@put b blob 0,0 1,0 1,1")
        let taken = scene.reel.still.figures.filter { WrittenPainter().marks($0, scene.brush) != nil }.map(\.id)
        XCTAssertEqual(taken, ["d"])
        let flat = try WispLinearTests.scene(board.replacingOccurrences(of: "1,1 0,1\n@move", with: "1,0 0,0\n@move"))
        XCTAssertEqual(flat.reel.still.figures.filter { WrittenPainter().marks($0, flat.brush) != nil }.map(\.id), ["s"])
    }

    func testDrawsTheGroundOfAGridOnce() throws {
        let scene = try scene(board)
        let ground = try XCTUnwrap(LinearPainter().ground(scene.reel.still, scene.brush))
        XCTAssertFalse(ground.isEmpty)
        for mark in ground { XCTAssertTrue(scene.sheet.contains(mark.bounds)) }
    }

    func testThePlayEndsOnTheStillPicture() throws {
        let scene = try scene(board)
        for id in ["u", "v", "w", "L", "T"] {
            let (end, still) = (try scene.ink(id, at: scene.length), try scene.ink(id))
            XCTAssertEqual(end.count, still.count, id)
            for (a, b) in zip(end, still) { XCTAssertTrue(a.bounds.isClose(to: b.bounds), id) }
        }
    }

    /// No trembling: between two frames nothing jumps, not even while a shape goes flat.
    func testNothingJumpsFromOneFrameToTheNext() throws {
        let answers = [board, "@board grid \"Flat\" -3..3 -2..2\n@put s polygon 0,0 1,0 1,1 0,1\n@put c circle 1,1 1\n@put u arrow 1,-1 \"u\"\n@put T matrix 0.5,0.5 0.5,0.5\n@move apply T"]
        for answer in answers {
            let scene = try scene(answer)
            let ids = scene.reel.still.figures.map(\.id).filter { !["T", "L"].contains($0) }
            for step in 0 ..< 240 {
                let times = [step, step + 1].map { scene.length * Double($0) / 240 }
                for id in ids {
                    let boxes = times.map { time -> CGRect in
                        let figure = scene.reel.frame(at: time).figure(id)
                        let marks = figure.flatMap { LinearPainter().marks($0, scene.brush) ?? PlainPainter().marks($0, scene.brush) } ?? []
                        return marks.filter { $0.opacity > 0.1 }.map(\.bounds).reduce(CGRect.null) { $0.union($1) }
                    }
                    XCTAssertTrue(boxes[0].isClose(to: boxes[1], 9), "\(id) at \(step): \(boxes)")
                }
            }
        }
    }

    func testAShapeThatGoesFlatStaysInSight() throws {
        let flat = try scene("@board grid \"Flat\" -3..3 -2..2\n@put s polygon 0,0 1,0 1,1 0,1\n@put c circle 0,0 1\n@put T matrix 0.5,0.5 0.5,0.5")
        for id in ["s", "c"] {
            let box = try flat.ink(id).map(\.bounds).reduce(CGRect.null) { $0.union($1) }
            XCTAssertGreaterThan(box.width, 40)
            XCTAssertGreaterThan(box.height, 40)
        }
        let zero = try scene("@board grid \"Zero\" -3..3 -2..2\n@put s polygon 0,0 1,0 1,1 0,1\n@put u arrow 1,1\n@put L span 1,1\n@put T matrix 0,0 0,0")
        for id in ["s", "u", "L"] { XCTAssertFalse(try zero.ink(id).isEmpty, id) }
    }

    func testANameOfALineStandsOnThePaper() throws {
        for (view, way) in [("-2..5 -1..3", "-1,-1"), ("-3..3 -2..2", "0,1"), ("-5..1 -4..1", "1,3"), ("1..5 1..4", "1,1")] {
            let scene = try scene("@board grid \"Span\" \(view)\n@put L span \(way) \"line\"")
            let figure = try XCTUnwrap(scene.reel.still.figure("L"))
            let spots = try XCTUnwrap(LinearPainter().labelSpots(figure, scene.brush))
            for spot in spots { XCTAssertTrue(scene.room.shows(spot), "\(view): \(spot)") }
        }
    }

    func testNothingIsDrawnOffThePaper() throws {
        let scene = try scene("@board grid \"Far\" -2..2 -2..2\n@put u arrow 40,3\n@put v arrow -9,9 9,8\n@put L span 1,7\n@put s polygon -9,-9 9,-9 0,9\n@put T matrix 3,1 1,3")
        let room = scene.room.reach.insetBy(dx: -14, dy: -14)
        for mark in scene.still.flatMap(\.marks) where !mark.bounds.isNull { XCTAssertTrue(room.contains(mark.bounds), "\(mark.bounds)") }
    }
}
