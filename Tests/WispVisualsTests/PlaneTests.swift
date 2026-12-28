import CoreGraphics
import WispCanvas
import XCTest
@testable import WispVisuals

/// Wisp's own plane next to stages: it is read, shown and moved as ever, and there is no second one.
final class PlaneTests: XCTestCase {
    /// Those of Wisp's prompt and of its pictures.
    private let planes = [
        "@board plane \"A shear\"\n@matrix 1 1 0 1\nThe grid leans, and every area stays the same.\n@focus eigen\nOnly horizontal lines stay put.",
        "@board plane \"What $A$ does to the plane\"\n@vector 1 2 \"v\"\n@matrix 2 1 1 3\n@focus eigen", "@board plane \"A quarter turn\"\n@vector 2 1 \"v\"\n@matrix 0 -1 1 0",
        "@board plane \"A reflection swaps the axes\"\n@matrix 0 1 1 0\n@focus area", "@board plane \"Down to a line\"\n@vector 2 1 \"v\"\n@matrix 1/2 1/2 1/2 1/2\n@focus kernel",
        "@board plane \"Twice, and nothing is left\"\n@matrix 0 1 0 0", "@board plane \"As far as it goes\"\n@vector 3 -2 \"v\"\n@matrix 20 20 20 -20",
        "@board plane \"Four\"\n@vector 1 2 \"v\"\n@vector -2 1 \"w\"\n@vector 2 -1 \"$u_1$\"\n@vector -1 -2 \"rain today\"\n@matrix 2 1 -1 1/2\n@focus v",
        "@board plane \"Rounded\"\n@matrix 0.5 0.3 0.2 0.1\n@matrix 0.5 0.3 0.2 0.1", "@matrix 1 1 0 1", "@board plane \"Half a turn\"\n@matrix -1 0 0 -1",
    ]

    private func sheet(_ answer: String) -> LiveBoard {
        var splitter = ReplySplitter()
        return (splitter.feed(answer) + splitter.finish()).reduce(LiveBoard()) { $0.applying($1) }
    }

    private func laidOut(_ answer: String) -> LaidOutSheet { SheetLayout.layout(visual(answer).sheet, in: CGSize(width: 660, height: 560)) }

    func testEveryPlaneIsReadAsEver() {
        for answer in planes {
            let read = visual(answer)
            XCTAssertNil(read.stage, answer)
            XCTAssertEqual(read.unread, [], answer)
            XCTAssertEqual(read.sheet, sheet(answer), answer)
            XCTAssertNotNil(InkPlane(laidOut(answer)), answer)
        }
    }

    /// A matrix moves in one way, whichever board it is on.
    func testStagesMoveByTheLawOfThePlane() throws {
        var random = SeededRandom(seed: 21)
        func entry() -> Int { Int.random(in: -40 ... 40, using: &random) }
        let some = (0 ..< 600).map { _ in [entry(), entry(), entry(), entry()] } + [[-10, 0, 0, -10], [10, 0, 0, 10], [10, 10, 0, 10], [0, 0, 0, 0], [0, 10, 10, 0], [-30, 0, 0, -30]]
        for entries in some {
            let numbers = try entries.map { try XCTUnwrap(PlaneNumber("\($0)/10")) }
            let way = PlaneMotion(Matrix2(numbers[0], numbers[1], numbers[2], numbers[3]))
            let map = LinearMap(Double(entries[0]) / 10, Double(entries[1]) / 10, Double(entries[2]) / 10, Double(entries[3]) / 10)
            for part in [0, 0.2, 0.5, 0.9, 1] {
                let (mine, theirs) = (map.part(part), way.map(at: part))
                for (a, b) in [(mine.a, theirs[0, 0]), (mine.b, theirs[1, 0]), (mine.c, theirs[0, 1]), (mine.d, theirs[1, 1])] {
                    XCTAssertEqual(a, b, accuracy: 1e-9, "\(entries) at \(part)")
                }
            }
        }
        let reel = try reel("@board grid \"A\" -2..2 -2..2\n@put T matrix 1,1 0,1\n@move apply T")
        XCTAssertEqual(reel.length, PlaneMotion.duration)
    }

    // MARK: - Moving

    private func pixels(_ size: CGSize, _ draw: (CGContext) -> Void) throws -> [UInt8] {
        let (width, height) = (Int(size.width), Int(size.height))
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: size.height))
            draw(context)
        }
        return bytes
    }

    private func difference(_ first: [UInt8], _ second: [UInt8]) -> Double {
        Double(zip(first, second).filter { abs(Int($0) - Int($1)) > 24 }.count) / Double(max(first.count, 1))
    }

    /// The player and the films show the engine's own drawing, and end on it.
    func testThePlaneIsDrawnByTheEngine() throws {
        for answer in planes.prefix(5) {
            let board = laidOut(answer)
            let plane = try XCTUnwrap(InkPlane(board))
            XCTAssertEqual([plane.length, plane.keyTimes[0], plane.keyTimes[1]], [1.6, 0, 1.6])
            let rest = try pixels(plane.size) { board.draw(in: $0, on: board.size) }
            let end = try pixels(plane.size) { plane.drawSheet(in: $0, at: plane.length, displayScale: 1) }
            let start = try pixels(plane.size) { plane.drawSheet(in: $0, at: 0, displayScale: 1) }
            XCTAssertLessThan(difference(rest, end), 0.002, answer)
            XCTAssertGreaterThan(difference(start, end), 0.004, answer)
        }
    }

    /// What the button, "play it again", the shelf and a circle ask is answered for both in the same words.
    func testAPlaneAndAStageAnswerTheSameQuestions() throws {
        let plane = LaidOutVisual.sheet(laidOut(planes[1]))
        let scene = StageScene(try reel("@board grid \"A\" -2..2 -2..2 play\n@put v arrow 1,1 \"v\"\n@put T matrix 1,1 0,1\n@move apply T"), painters: [])
        let still = StageScene(try reel("@board grid \"A\" -2..2 -2..2\n@put v arrow 1,1 \"v\""), painters: [])
        for board in [plane, .stage(scene)] {
            XCTAssertEqual(board.motion, .plane, "both move, and know how")
            XCTAssertEqual(board.picture?.length, PlaneMotion.duration)
            XCTAssertFalse(board.parts.isEmpty)
        }
        XCTAssertEqual(LaidOutVisual.stage(still).motion?.isOffered, false)
        XCTAssertNil(LaidOutVisual.stage(still).picture)
        XCTAssertNil(LaidOutVisual.sheet(laidOut("@board flow \"A\"\n@node a \"B\"")).motion)
        XCTAssertNotEqual(LaidOutVisual.stage(still), .stage(scene))
    }

    /// The finished sheet, for a file, is the picture that a play ends on.
    func testAPlayEndsOnTheSheetThatIsSaved() throws {
        let scene = StageScene(try reel("@board grid \"A\" -2..2 -2..2\n@put v arrow 1,1 \"v\"\n@put h 1 \"h\"\n@put P h,-1 \"P\"\n@move run h -1\n@move turn v 90"), painters: [])
        let saved = try pixels(scene.size) { LaidOutVisual.stage(scene).draw(in: $0, on: scene.size) }
        func difference(at time: Double) throws -> Double {
            self.difference(saved, try pixels(scene.size) { scene.drawSheet(in: $0, at: time, displayScale: 1) })
        }
        XCTAssertLessThan(try difference(at: scene.length), 0.002)
        XCTAssertGreaterThan(try difference(at: 0), 0.004)
    }

    func testOnlyAPlaneIsOne() {
        XCTAssertNil(InkPlane(laidOut("@board flow \"A\"\n@node a \"B\"")))
        XCTAssertNil(InkPlane(laidOut("@board text \"A\"\n@text \"B\"")))
    }

    func testOneSettingForBoth() {
        func choice(_ occasion: MotionChoice.Occasion, _ setting: MotionSetting = .automatic, reduces: Bool = false) -> MotionChoice {
            MotionChoice(.plane, occasion, setting: setting, reducesMotion: reduces)
        }
        XCTAssertEqual([choice(.arrived), choice(.reopened), choice(.none)], [.play, .play, .offer(needsSteps: false)])
        XCTAssertEqual([choice(.arrived, .whenAsked), choice(.arrived, .never), choice(.arrived, reduces: true)], [.offer(needsSteps: false), .still, .offer(needsSteps: false)])
    }

    // MARK: - Lines that got mixed up

    func testAPlaneIsNotLostBecauseOfWordsForStages() {
        for line in ["@board plane \"A shear\" -2..4 -1..3 play", "@board plane -2..4 \"A shear\" offer", "@board plane \"A shear\" \"twice\""] {
            XCTAssertEqual(visual(line + "\n@matrix 1 1 0 1").sheet, sheet("@board plane \"A shear\"\n@matrix 1 1 0 1"), line)
        }
        let moved = visual("@board plane \"A shear\"\n@matrix 1 1 0 1\n@move apply A")
        XCTAssertEqual(moved, visual("@board plane \"A shear\"\n@matrix 1 1 0 1"), "it moves by itself")
    }

    /// Before there is a matrix, nothing of a plane is on the paper, so nothing changes under anybody's eyes.
    func testFiguresUnderAnEmptyPlaneComeOnSquaredPaper() throws {
        let read = visual("@board plane \"Span\"\n@vector 1 1/2 \"v\"\n@vector 0 1 \"$u_1$\"\n@put L span v")
        XCTAssertEqual(read.unread, [])
        XCTAssertEqual(read.sheet, LiveBoard())
        let stage = try XCTUnwrap(read.stage)
        XCTAssertEqual([stage.title, stage.kind.rawValue], ["Span", "grid"])
        XCTAssertEqual(stage.things.map(\.id), ["v", "v2", "L"])
        XCTAssertEqual(Reel(stage).still.figure("v")?.form, .arrow(from: .origin, to: Spot(1, 0.5)))
    }

    /// The app gives such a line a board of its own beside the open one. Here it must not get lost without a word, or hide what is there.
    func testALineForAnotherBoardHasNoPlace() {
        let (plane, stage) = (visual("@board plane \"A\"\n@matrix 1 1 0 1"), visual("@board grid \"A\"\n@put u arrow 1,1"))
        let (put, matrix) = (visual("@put P 1,2").stage?.things.first, visual("@matrix 1 1 0 1").sheet.math.plane.matrix)
        guard let put, let matrix else { return XCTFail("the lines cannot be read") }
        XCTAssertFalse(plane.takes(.stage(.put(put))))
        XCTAssertFalse(stage.takes(.math(.matrix(matrix))))
        XCTAssertTrue(plane.takes(.math(.matrix(matrix))) && stage.takes(.stage(.put(put))))
        XCTAssertTrue(stage.takes(.draw(.circle(around: .zero))) && stage.takes(.draw(.clear)) && stage.takes(.math(.board(kind: .plane))))
        XCTAssertTrue(visual("@board plane \"A\"").takes(.stage(.put(put))))
        let kept = plane.applying(.stage(.put(put)))
        XCTAssertEqual(kept.sheet, plane.sheet)
        XCTAssertEqual(kept.unread.count, 1)
    }
}
