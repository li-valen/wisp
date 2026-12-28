import CoreGraphics
import WispCanvas
@testable import WispVisuals
import XCTest
@testable import WispLinear

/// What a matrix does to the names on squared paper.
final class CarriedNamesTests: XCTestCase {
    private func name(_ id: String, in scene: StageScene) throws -> CGRect {
        let words = try XCTUnwrap(scene.still.first { $0.id == "@name " + id }?.marks.first, id).bounds.insetBy(dx: 3, dy: 3)
        return words
    }

    private func distance(_ frame: CGRect, _ point: CGPoint) -> CGFloat { hypot(max(frame.minX - point.x, 0, point.x - frame.maxX), max(frame.minY - point.y, 0, point.y - frame.maxY)) }

    /// `v` is what the matrix was applied to, and stays there. What became of it is called something else.
    func testANameStaysWhereItsVectorWas() throws {
        let scene = try scene("@board grid \"A\" -4..4 -3..3 play\n@put u arrow 1,0 \"u\"\n@put P 0,1 \"P\"\n@put T matrix 2,1 1,2\n@move apply T")
        for (id, start, end) in [("u", Spot(1, 0), Spot(2, 1)), ("P", Spot(0, 1), Spot(1, 2))] {
            XCTAssertLessThan(distance(try name(id, in: scene), scene.room.point(start)), 22, id)
            XCTAssertLessThan(distance(try name("@image " + id, in: scene), scene.room.point(end)), 22, id)
        }
        // During the play its own name does not move, and the new one is not there yet.
        let words = scene.still.first { $0.id == "@name u" }?.marks.first?.bounds
        for part in [0.0, 0.4, 0.7] {
            let marks = scene.moving(at: scene.length * part).filter(\.isWords)
            XCTAssertTrue(marks.contains { $0.bounds == words })
            XCTAssertEqual(marks.count, 2, "\(part)")
        }
        XCTAssertEqual(scene.moving(at: scene.length).filter(\.isWords).count, 4)
    }

    /// The usual board about eigenvectors names the images itself. Then nothing says a second time what they are.
    func testAnImageThatHasANameGetsNoOther() throws {
        let scene = try scene("""
        @board grid "Eigenvectors" -4..4 -3..3 play
        @put K span 1,1 lilac
        @put u arrow 1,1 "$v_1$"
        @put w arrow 1,-1 "$v_2$"
        @put T matrix 1,2 2,1
        @put a arrow T(u) "$Tv_1 = 3v_1$"
        @move apply T
        """)
        let ids = scene.still.map(\.id)
        XCTAssertFalse(ids.contains("@name @image u"))
        XCTAssertTrue(ids.contains("@name @image w"))
        XCTAssertLessThan(distance(try name("u", in: scene), scene.room.point(Spot(1, 1))), 34)
        XCTAssertLessThan(distance(try name("a", in: scene), scene.room.point(Spot(3, 3))), 40)
        // The line stays, and says how much longer everything on it gets.
        XCTAssertTrue(ids.contains("@name @image K"))
        // The old tip has a stroke across the longer arrow.
        XCTAssertEqual(try scene.ink("u").count, 4)
    }

    /// Whoever writes "Tv" on the vector v means what became of it, and "det T" in the square is about its image.
    func testANameOfTheResultBelongsToTheResult() throws {
        let board = "@board grid \"A\" -2..5 -2..4 play\n@put s polygon 0,0 1,0 1,1 0,1 \"\\\\det T\"\n@put v arrow 1,0 \"Tv\"\n@put e arrow 0,1 \"T e_1\"\n@put w arrow 1,1 \"w=u+v\"\n@put T matrix 2,1 1,2\n@move apply T"
        let tags = try scene(board).names.tags
        XCTAssertEqual(tags.filter(\.isResult).map(\.figure), ["s", "v", "e"])
        XCTAssertEqual(tags.filter { $0.figure == "w" }.map(\.label), ["w=u+v", "$T\\,w$"])
    }

    /// "area 5" is only true at the end. On the way the number is that of the shape.
    func testAnAreaGrowsWithItsShape() throws {
        let scene = try scene("@board grid \"Area\" -1..6 -1..5 play\n@put s polygon 0,0 1,0 1,1 0,1 \"area 5\"\n@put T matrix 2,1 -1,2\n@move apply T")
        let tag = try XCTUnwrap(scene.names.tags.first)
        XCTAssertEqual(tag.area?.value, 5)
        for (part, area) in [(0.0, 1.0), (1, 5)] {
            let figure = try XCTUnwrap(scene.reel.frame(at: scene.length * part).figure("s"))
            XCTAssertEqual(try XCTUnwrap(StageForm.area(of: figure.form)), area, accuracy: 1e-9)
        }
        XCTAssertEqual(tag.area?.text(1), "area 1.0")
        // Named after what it was, it keeps that, and the image gets the new one.
        let other = try WispLinearTests.scene("@board grid \"Area\" -1..6 -1..5\n@put s polygon 0,0 1,0 1,1 0,1 \"area 1\"\n@put T matrix 2,1 -1,2")
        XCTAssertEqual(other.names.tags.map(\.label), ["area 1", "area 5"])
    }

    /// Words that say something about the result are not there before it is.
    func testAResultIsNotThereTooEarly() throws {
        let scene = try scene("@board grid \"Area\" -1..6 -1..5 play\n@put s polygon 0,0 1,0 1,1 0,1 \"5 times as large\"\n@put T matrix 2,1 -1,2\n@move apply T")
        XCTAssertTrue(scene.moving(at: scene.length * 0.3).filter(\.isWords).isEmpty)
        XCTAssertEqual(scene.moving(at: scene.length).filter(\.isWords).count, 1)
        // The same when a number runs in the shape, and not when it is only turned.
        let shape = "@board sketch \"A\" -4..4 -3..3 play\n@put h 2\n@put s polygon 0,0 h,0 h,h 0,h \"4 square miles\"\n@move "
        for (step, count) in [("run h 1", 0), ("turn s 90", 1)] {
            let scene = try WispLinearTests.scene(shape + step)
            XCTAssertEqual(scene.moving(at: scene.length * 0.3).filter { $0.isWords && !$0.bounds.isEmpty }.count - scene.names.axisNumbers.count, count, step)
        }
    }

    /// The first vector has the coral of Wisp on squares and in space, as it has on Wisp's plane.
    func testTheFirstVectorHasOneColorEverywhere() throws {
        let coral = CanvasTheme.light.coral.tint
        XCTAssertTrue(try scene("@board grid \"A\" -2..2 -2..2\n@put u arrow 1,1 coral").ink("u").allSatisfy { $0.color == coral })
        XCTAssertTrue(try stamped("space:u(1,2,1)").ink("s").contains { $0.color == coral })
    }
}
