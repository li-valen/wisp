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

    /// The diagonals of a cube turn with its corners: a line between two things goes where they go, all the way.
    func testALineGoesAlongWithTheThingsItJoins() throws {
        let scene = try scene(board("""
        @put h 90
        @put A 5+2cos(h*pi/180),3+2sin(h*pi/180)
        @put B 5-2cos(h*pi/180),3-2sin(h*pi/180)
        @put l line A B
        @put a arrow A B
        @move run h 0
        """))
        for time in stride(from: 0, through: scene.length, by: scene.length / 8) {
            let frame = scene.reel.frame(at: time), ends = try ["A", "B"].map { scene.room.point(try XCTUnwrap(frame.figure($0)?.form.place)) }
            for id in ["l", "a"] {
                let course = scene.inked(try XCTUnwrap(frame.figure(id)))[0].course
                for (tip, end) in zip([course.first, course.last], ends) {
                    let tip = try XCTUnwrap(tip)
                    XCTAssertLessThan(hypot(tip.x - end.x, tip.y - end.y), 16, "\(id) at \(time)")
                }
            }
        }
    }

    /// A vector ends exactly where it ends, and so does an arrow to a place that is written out.
    func testLeavesVectorsAlone() throws {
        let vectors = try reel(board("@put p 3,2\n@put u arrow p", "grid"))
        XCTAssertNil(Links(vectors, SketchPlan())["u"])
        XCTAssertNil(Links(try reel(board("@put p 3,2\n@put u arrow p+(1,0) 5,5")), SketchPlan())["u"])
    }

    /// However little room there is between two drawings, an arrow never runs over one of them, and the one back stands on the other side.
    func testAnArrowNeverRunsOverWhatItJoins() throws {
        for way in [Spot(1, 0), Spot(0, 1), Spot(-0.8, 0.6), Spot(0.6, 0.8)] {
            for step in 0 ... 14 {
                // From two hearts that lie on each other to a gap of some 60 points.
                let far = way * (0.6 + Double(step) * 0.22), other = Spot(5, 3) + far
                let scene = try scene(board("@put h stamp heart 5,3 1.6 \"Heart\"\n@put l stamp server \(other.x),\(other.y) 1.2\n@put a arrow h l\n@put b arrow l h"))
                let bodies = try ["h", "l"].map { id in (try scene.figure(id), scene.room.point(try XCTUnwrap(scene.figure(id).form.place))) }
                let courses = try ["a", "b"].map { try scene.ink($0).flatMap(\.course) }
                for (figure, place) in bodies {
                    let body = try XCTUnwrap(Body(figure, scene.room, SketchPlan()))
                    // The hand of the pen strays by half a point.
                    XCTAssertTrue(courses.joined().allSatisfy { body.isClear(CGPoint(x: place.x + ($0.x - place.x) * 1.02, y: place.y + ($0.y - place.y) * 1.02), of: place) }, "\(way) \(step)")
                }
                XCTAssertTrue(courses.allSatisfy { box($0).width + box($0).height > 20 }, "\(way) \(step)")
                XCTAssertGreaterThan(hypot(courses[0][0].x - courses[1][0].x, courses[0][0].y - courses[1][0].y), 12)
            }
        }
    }

    private func box(_ points: [CGPoint]) -> CGRect { points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) } }

    /// The everyday board: many arrows with words on them. No name lies on a drawing, on an arrow or on another name.
    func testNamesKeepOffDrawingsAndArrows() throws {
        let scene = try scene("""
        @board sketch "How a request finds its server" 0..12 0..7
        @put a stamp laptop 2,2 2 "Browser"
        @put b stamp book 2,5.5 1.8 "Name server"
        @put c stamp server 7,2 2 "Web server"
        @put d stamp database 10.8,2 1.6 "Data"
        @put p arrow a b "asks for the address"
        @put q arrow b a "sends the number"
        @put r arrow a c "asks for the page"
        @put s arrow c a "sends the page"
        @put t arrow c d "looks it up"
        """)
        let names = try "abcdpqrst".map { try scene.name(String($0)) }
        for (index, name) in names.enumerated() {
            XCTAssertFalse(names[..<index].contains { $0.insetBy(dx: 2, dy: 2).intersects(name) }, "\(index)")
            for id in "abcd" { XCTAssertFalse(bounds(try scene.ink(String(id))).insetBy(dx: 3, dy: 3).intersects(name), "\(index) on \(id)") }
            for id in "pqrst" { XCTAssertFalse(try scene.ink(String(id)).flatMap(\.course).contains(where: name.insetBy(dx: 1, dy: 3).contains), "\(index) on \(id)") }
        }
        // Drawings of different heights next to each other have their names on one line.
        XCTAssertEqual(Set(try "acd".map { try scene.name(String($0)).minY.rounded() }).count, 1)
    }

    /// Where nothing is free beside an arrow, its words go under the picture.
    func testWordsWithoutRoomGoUnderThePicture() throws {
        let row = (0 ..< 6).map { "@put s\($0) stamp box \(0.9 + Double($0) * 1.65),3 1.4\n@put t\($0) stamp box \(0.9 + Double($0) * 1.65),4.5 1.4\n@put u\($0) stamp box \(0.9 + Double($0) * 1.65),1.5 1.4" }
        let scene = try scene(board(row.joined(separator: "\n") + "\n@put a arrow s2 s3 \"a rather long name for this\""))
        let words = try XCTUnwrap(scene.still.first { $0.id == "@name a" }?.marks.last { $0.isWords })
        XCTAssertTrue(scene.room.page.foot.insetBy(dx: 0, dy: -6).contains(words.bounds.insetBy(dx: 3, dy: 3)), "\(words.bounds)")
    }

    /// What comes with later words moves nothing that is there.
    func testNothingMovesWhenMoreArrives() throws {
        let lines = ["@put p stamp person 2,3 2 \"You\"", "@put s stamp server 8,3 2 \"Server\"", "@put a arrow p s \"asks\"", "@put b arrow s p \"answers\"", "@put V blob 1,1 5,5 9,1"]
        let scenes = try lines.indices.map { try scene(board(lines[...$0].joined(separator: "\nAnd then.\n"))) }
        for (before, after) in zip(scenes, scenes.dropFirst()) {
            for figure in before.reel.still.figures {
                XCTAssertEqual(before.inked(figure).map(\.bounds), try after.ink(figure.id).map(\.bounds), figure.id)
                XCTAssertEqual(before.frame(ofName: figure), after.frame(ofName: try after.figure(figure.id)), figure.id)
            }
        }
    }
}
