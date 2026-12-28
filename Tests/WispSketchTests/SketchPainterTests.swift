import WispCanvas
import XCTest
@testable import WispSketch
@testable import WispVisuals

final class SketchPainterTests: XCTestCase {
    private func board(_ lines: String, _ kind: String = "sketch") -> String { "@board \(kind) \"Things\" 0..10 0..6\n" + lines }

    func testLeavesWhatItDoesNotKnowToTheOthers() throws {
        let reel = try reel(board("@put f x\n@put u arrow 1,1\n@put h 2", "grid"))
        let brush = StageScene(reel, painters: []).brush
        for figure in reel.still.figures { XCTAssertNil(SketchPainter(reel).marks(figure, brush), figure.id) }
    }

    // MARK: - Shapes

    func testOnlyAColorFillsAShape() throws {
        let scene = try scene(board("@put p polygon 1,1 3,1 2,3 coral\n@put q polygon 4,1 6,1 5,3 ink"))
        XCTAssertEqual(try scene.ink("p").count, 2)
        XCTAssertEqual(try scene.ink("q").count, 1)
    }

    func testARightAngleIsSquare() throws {
        let scene = try scene(board("@put r angle 3,1 1,1 1,3\n@put a angle 7,1 5,1 6.5,2.5\n@put n angle 3,4 1,4 1.009,5"))
        XCTAssertLessThan(try scene.ink("r")[0].bounds.width, 16)
        XCTAssertGreaterThan(try scene.ink("a")[0].bounds.width, 20)
        XCTAssertLessThan(try scene.ink("n")[0].bounds.width, 16, "written with few digits")
    }

    /// Passing 90 degrees on its way, an angle would flash a square for one frame.
    func testAnAngleThatMovesStaysRound() throws {
        let reel = try reel(board("@put a 120\n@put t angle 3,1 1,1 1+2cos(a*pi/180),1+2sin(a*pi/180)\n@move run a 60"))
        let scene = StageScene(reel, painters: [SketchPainter(reel)])
        let widths = stride(from: 0, through: reel.length, by: 1 / 240).compactMap { time in
            reel.frame(at: time).figure("t").map { scene.inked($0)[0].bounds.width }
        }
        XCTAssertGreaterThan(widths.min() ?? 0, 20)
    }

    func testTheNameOfAnAngleStandsInItsOpening() throws {
        let scene = try scene(board("@put a angle 5,1 1,1 4,4 \"a\""))
        let (name, corner) = (try scene.name("a"), scene.room.point(Spot(1, 1)))
        let turn = atan2(corner.y - name.midY, name.midX - corner.x) * 180 / .pi
        XCTAssertEqual(turn, 22.5, accuracy: 4)
        XCTAssertFalse(bounds(try scene.ink("a")).intersects(name.insetBy(dx: 2, dy: 2)))
    }

    func testALargeSetIsNamedNearItsTop() throws {
        let scene = try scene(board("@put V blob 1,3 2,5.5 5,5.6 6,3 5,0.6 2,0.5 \"V\"\n@put K blob 8,3 8.5,3.6 9,3 8.5,2.4 \"K\""))
        XCTAssertLessThan(try scene.name("V").midY, bounds(try scene.ink("V")).minY + 40)
        XCTAssertEqual(try scene.name("K").midY, bounds(try scene.ink("K")).midY, accuracy: 4)
    }

    /// Also when the shape that they are the corners of comes later.
    func testCornersAreNamedOutsideOfTheirFigure() throws {
        let scene = try scene(board("@put A 2,1 \"A\"\n@put B 8,1 \"B\"\n@put C 5,5 \"C\"\n@put t polygon A B C"))
        let ring = CGPath.ring(scene.room.points([Spot(2, 1), Spot(8, 1), Spot(5, 5)]))
        for id in ["A", "B", "C"] {
            let name = try scene.name(id)
            XCTAssertTrue(ring.intersection(CGPath(rect: name, transform: nil)).isEmpty, id)
        }
    }

    func testANameNeverFallsOffThePaper() throws {
        for y in [0.05, 5.95] {
            let scene = try scene(board("@put q stamp bracedown 5,\(y) 4 \"three\"\n@put s stamp house 1,\(y) 1 \"home\"\n@put d 9.98,\(y) \"a dot\""))
            for id in ["q", "s", "d"] { XCTAssertTrue(scene.room.area.insetBy(dx: -6, dy: -6).contains(try scene.name(id)), "\(id) at \(y)") }
        }
    }

    func testCirclesSideBySideAreNamedApart() throws {
        let scene = try scene(board("@put A circle 3.8,3 2.2 \"Even\"\n@put B circle 6.2,3 2.2 \"Divisible by three\""))
        let (first, second) = (try scene.name("A"), try scene.name("B"))
        XCTAssertFalse(first.intersects(second))
        XCTAssertFalse(first.intersects(bounds(try scene.ink("B"))))
    }

    func testNothingLeavesThePaper() throws {
        let scene = try scene(board("@put p polygon -5,-5 20,1 3,20\n@put s stamp house 10,6 4\n@put c circle 0,0 9 dashed\n@put l path -9,3 4,4 30,1\n@put b stamp brace 0,0 8"))
        for id in ["p", "s", "c", "l", "b"] {
            let ink = bounds(try scene.ink(id))
            XCTAssertTrue(ink.isNull || scene.room.reach.insetBy(dx: -4, dy: -4).contains(ink), "\(id): \(ink)")
        }
    }

    // MARK: - Movement

    /// Nothing trembles: a thing keeps the number of its marks and of their points while it moves.
    func testInkStaysTheSameWhileItMoves() throws {
        let scene = try scene(board("""
        @put s stamp cell 8,3 2 "Cell"
        @put b blob 4,3 5,4 6,3 5,2
        @move slide s 2,3
        @move turn b 90
        """))
        let counts = stride(from: 0, through: scene.length, by: 0.1).map { time in scene.reel.frame(at: time).figures.map { scene.inked($0).map(\.course.count).count } }
        XCTAssertEqual(Set(counts).count, 1)
    }

    func testAPlayEndsOnTheStillPicture() throws {
        let scene = try scene(board("@put s stamp cell 8,3 2 \"Cell\"\n@put a stamp person 2,3 2\n@put l arrow a s\n@move slide s 5,1\n@move trace l"))
        let (end, still) = (scene.marks(at: scene.length).filter { $0.opacity > 0 }, scene.still.flatMap(\.marks))
        XCTAssertEqual(end.map(\.bounds), still.map(\.bounds))
    }
}
