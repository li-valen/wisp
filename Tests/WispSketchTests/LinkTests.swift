import WispCanvas
import XCTest
@testable import WispSketch
@testable import WispVisuals

final class LinkTests: XCTestCase {
    private func board(_ lines: String, _ kind: String = "sketch") -> String { "@board \(kind) \"Things\" 0..10 0..6\n" + lines }
    private let two = "@put p stamp person 2,3 2 \"You\"\n@put s stamp server 8,3 2 \"Server\"\n"

    func testAnArrowStopsAtTheEdgeOfWhatItJoins() throws {
        let scene = try scene(board(two + "@put a arrow p s \"asks\""))
        let (arrow, first, last) = (bounds(try scene.ink("a")), bounds(try scene.ink("p")), bounds(try scene.ink("s")))
        XCTAssertGreaterThan(arrow.minX, first.maxX)
        XCTAssertLessThan(arrow.maxX, last.minX)
        XCTAssertLessThan(last.minX - arrow.maxX, 16, "it reaches the server")
        XCTAssertFalse(arrow.intersects(try scene.name("a").insetBy(dx: 1, dy: 1)))
    }

    func testTheWayBackIsAnotherLine() throws {
        let scene = try scene(board(two + "@put a arrow p s\n@put b arrow s p"))
        let (there, back) = (bounds(try scene.ink("a").prefix(1).map { $0 }), bounds(try scene.ink("b").prefix(1).map { $0 }))
        XCTAssertLessThan(there.minY, back.minY)
        XCTAssertGreaterThan(back.maxY - there.minY, 20)
    }

    /// A round thing has empty corners, and the arrow goes through them.
    func testReachesRoundThingsFromACorner() throws {
        let scene = try scene(board("@put c stamp ball 8,5 2\n@put p stamp ball 2,1 2\n@put a arrow p c"))
        let tip = try XCTUnwrap(try scene.ink("a")[0].course.last), middle = scene.room.point(Spot(8, 5))
        let edge = 0.92 * scene.room.scale.height
        XCTAssertEqual(hypot(tip.x - middle.x, tip.y - middle.y) - edge, 8, accuracy: 4)
    }

    func testAnArrowToItselfIsALoopOnTop() throws {
        let scene = try scene(board("@put s stamp server 5,2 2\n@put l arrow s s \"again\""))
        let (loop, server) = (bounds(try scene.ink("l")), bounds(try scene.ink("s")))
        XCTAssertLessThan(loop.maxY, server.minY + 2)
        XCTAssertGreaterThan(loop.height, 24)
        XCTAssertLessThan(try scene.name("l").maxY, loop.minY + 6)
    }

    func testAnArrowFromBelowStopsUnderTheName() throws {
        let scene = try scene(board("@put s stamp server 5,4 2 \"Server\"\n@put d 5,0.4\n@put a arrow d s"))
        XCTAssertGreaterThan(bounds(try scene.ink("a")).minY, try scene.name("s").maxY - 1)
    }

    func testStopsAtShapesAndDots() throws {
        let scene = try scene(board("@put V circle 2,3 1.5\n@put d 8,3\n@put a arrow V d\n@put l line V d"))
        let (circle, scale) = (scene.room.point(Spot(3.5, 3)).x, scene.room.point(Spot(8, 3)).x)
        for id in ["a", "l"] {
            let ink = bounds(try scene.ink(id))
            XCTAssertGreaterThan(ink.minX, circle + 3, id)
            XCTAssertLessThan(ink.minX, circle + 14, id)
            XCTAssertLessThan(ink.maxX, scale - 6, id)
        }
    }

    /// A vector ends exactly where it ends, and so does an arrow to a place that is written out.
    func testLeavesVectorsAlone() throws {
        let vectors = try reel(board("@put p 3,2\n@put u arrow p", "grid"))
        XCTAssertNil(Links(vectors)["u"])
        XCTAssertNil(Links(try reel(board("@put p 3,2\n@put u arrow p+(1,0) 5,5")))["u"])
    }

    func testThingsThatTouchKeepTheirArrow() throws {
        let scene = try scene(board("@put p stamp person 4,3 3\n@put s stamp server 5,3 3\n@put a arrow p s"))
        XCTAssertFalse(try scene.ink("a").isEmpty)
    }

    /// What comes later moves nothing that is there.
    func testNothingMovesWhenMoreArrives() throws {
        let lines = ["@put p stamp person 2,3 2 \"You\"", "@put s stamp server 8,3 2 \"Server\"", "@put a arrow p s \"asks\"", "@put b arrow s p \"answers\"", "@put V blob 1,1 5,5 9,1"]
        let scenes = try lines.indices.map { try scene(board(lines[...$0].joined(separator: "\n"))) }
        for (before, after) in zip(scenes, scenes.dropFirst()) {
            for figure in before.reel.still.figures {
                XCTAssertEqual(before.inked(figure).map(\.bounds), try after.ink(figure.id).map(\.bounds), figure.id)
                XCTAssertEqual(before.frame(ofName: figure), after.frame(ofName: try after.figure(figure.id)), figure.id)
            }
        }
    }
}
