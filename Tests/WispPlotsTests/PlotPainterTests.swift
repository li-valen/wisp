import CoreGraphics
import WispCanvas
import XCTest
@testable import WispPlots
@testable import WispVisuals

final class PlotPainterTests: XCTestCase {
    /// `PlotPainter` draws the axes, so only with it do numbers of every size count.
    func testValuesInTheBillionsAndTrillionsAreOnThePaper() throws {
        for (range, formula) in [("1950..2020", "2.5e9*e^(0.0163*(x-1950))"), ("0..40", "2^x"), ("2000..2020 0..3e13", "1e13+5.5e11*(x-2000)"), ("0..5", "6.022e23*x")] {
            let start = ContinuousClock.now, scene = try stageScene("@board plot \"A\" \(range)\n@put f \(formula) \"f\"")
            XCTAssertFalse(scene.ink("f").isEmpty, formula)
            XCTAssertLessThan(start.duration(to: .now), .seconds(1), formula)
        }
    }

    func testANumberOfTheAxisNeverLeavesTheSheet() throws {
        let scene = try stageScene("@board plot \"Profit\" 0..10\n@put p 60000*(x-4)^2-1200000 \"profit\"\n@put z 4,-1200000 \"worst\"")
        let sheet = CGRect(origin: .zero, size: scene.size)
        for mark in scene.still.flatMap(\.marks) where mark.isWords { XCTAssertTrue(sheet.contains(mark.bounds), "\(mark.bounds)") }
    }

    /// A matrix that is nearly flat brings a very long piece of the curve onto the paper.
    func testACurveUnderAFlatMatrixIsQuick() throws {
        let start = ContinuousClock.now
        _ = try stageScene("@board plot \"A\" -5..5 0..1e6\n@put f x \"f\"\n@put T matrix 0,1 1,0")
        XCTAssertLessThan(start.duration(to: .now), .seconds(1))
    }

    func testLeavesWhatItDoesNotKnowToTheOthers() throws {
        let scene = try stageScene("@board sketch \"A\" -3..3 -2..2\n@put p polygon 0,0 1,0 1,1\n@put P 1,2\n@put u arrow 1,1\n@put l line 0,0 1,1")
        for figure in scene.reel.still.figures { XCTAssertNil(PlotPainter().marks(figure, scene.brush), figure.id) }
        XCTAssertNil(PlotPainter().ground(scene.reel.still, scene.brush))
    }

    // MARK: - The ground

    func testNumbersStandClearOfEverythingOnTheGround() {
        let views: [(ClosedRange<Double>, ClosedRange<Double>)] = [
            (-4 ... 4, -3 ... 3), (0 ... 10, 0 ... 100), (-1 ... 3, -1 ... 7), (90 ... 110, 5 ... 6), (-10 ... -5, -2000 ... -1000), (0 ... 1e-4, 0 ... 1e6), (-2 * .pi ... 2 * .pi, -1.5 ... 1.5),
            (-0.01 ... 0.3, -40000 ... 40000),
        ]
        for (x, y) in views {
            let brush = brush(x: x, y: y, axes: ("time in seconds", "height"))
            let marks = PlotGround(brush).marks
            let words = marks.filter(\.isText).map { $0.bounds.insetBy(dx: 3, dy: 3) }
            XCTAssertGreaterThan(words.count, 5, "\(x) \(y)")
            for (index, frame) in words.enumerated() {
                XCTAssertTrue(CGRect(origin: .zero, size: brush.room.page.size).insetBy(dx: 7, dy: 7).contains(frame), "\(x) \(y)")
                XCTAssertLessThanOrEqual(frame.maxY, brush.room.page.foot.minY + 1, "\(x) \(y)")
                XCTAssertFalse(words[(index + 1)...].contains { $0.intersects(frame) }, "\(x) \(y) \(frame)")
                let isCrossed = marks.flatMap(\.course).contains { frame.insetBy(dx: 1, dy: 3).contains($0) }
                XCTAssertFalse(isCrossed, "\(x) \(y) \(frame)")
            }
        }
    }

    // MARK: - Curves

    func testThePenDrawsPiecesOneAfterTheOther() {
        let routes = [[CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)], [CGPoint(x: 20, y: 0), CGPoint(x: 50, y: 0)]]
        XCTAssertEqual(CurveInk.parts(of: routes, reach: 0.125), [0.5, 0])
        XCTAssertEqual(CurveInk.parts(of: routes, reach: 0.625), [1, 0.5])
        XCTAssertEqual(CurveInk.parts(of: routes, reach: 1), [1, 1])
    }

    func testNothingIsDrawnOffThePaper() throws {
        let scene = try board("f 1/x", "g tan(x) dashed", "c 5cos(t),5sin(t) 0..2pi", "a area f 0.01..1", "b bars f 0.1..3 9", "q x*y=1", "F x,y", "P 9,9", "h exp(9x)", "s sin(x)*40", "r area f s -4..4", "n floor(x)")
        let room = scene.room.reach.insetBy(dx: -4, dy: -4)
        for mark in scene.still.filter({ $0.id != "@ground" }).flatMap(\.marks) where !mark.bounds.isNull { XCTAssertTrue(room.contains(mark.bounds), "\(mark.bounds) is not in \(room)") }
    }

    func testAnAreaIsExactAndSwept() throws {
        let scene = try board("f x^2", "a area f 0..1.5", "b area f 2 1..4")
        let (area, room) = (try XCTUnwrap(scene.ink("a").first).bounds, scene.room)
        XCTAssertEqual(area.minX, room.point(.origin).x, accuracy: 0.01)
        XCTAssertEqual(area.maxX, room.point(Spot(1.5, 0)).x, accuracy: 0.01)
        XCTAssertEqual(area.minY, room.point(Spot(0, 2.25)).y, accuracy: 4)
        XCTAssertLessThanOrEqual(try XCTUnwrap(scene.ink("b").first).bounds.maxX, room.reach.maxX + 0.01)
        let moving = try stageScene("@board plot \"A\" 0..4 0..4\n@put f x\n@put a area f 0..4\n@move trace a")
        let half = try XCTUnwrap(PlotPainter().marks(try XCTUnwrap(moving.reel.frame(at: moving.length / 2).figure("a")), moving.brush)?.first)
        XCTAssertEqual(half.bounds.maxX, moving.room.point(Spot(2, 0)).x, accuracy: 0.5)
    }

    func testBarsHaveOneLineAlongTheirTops() throws {
        let scene = try board("f x", "b bars f 0..3 3", "c bars f -3..3 6 left")
        let marks = scene.ink("b")
        XCTAssertEqual(marks.filter { !$0.course.isEmpty }.count, 1)
        let corners = [Spot(0, 0), Spot(0, 0.5), Spot(1, 0.5), Spot(1, 1.5), Spot(2, 1.5), Spot(2, 2.5), Spot(3, 2.5), Spot(3, 0)].map(scene.room.point)
        let course = marks.flatMap(\.course)
        for corner in corners { XCTAssertLessThan(try XCTUnwrap(course.map { $0.distance(to: corner) }.min()), 0.6) }
    }

    func testFieldArrowsPointTheRightWay() throws {
        let scene = try board("F 1,0 dashed", "G x,y")
        let places = FieldInk.places(in: scene.room)
        let zero = scene.room.point(.origin)
        XCTAssertGreaterThan(places.count, 60)
        XCTAssertTrue(places.allSatisfy { abs($0.x - zero.x) > 20 && abs($0.y - zero.y) > 20 && scene.room.area.contains($0) })
        let shafts = scene.ink("G").map(\.course).filter { !$0.isEmpty }
        XCTAssertTrue(shafts.allSatisfy { $0[$0.count - 1].distance(to: zero) > $0[0].distance(to: zero) }, "all of them run away from the middle")
    }

    // MARK: - Names

    func testEquationsAndFieldsHaveNames() throws {
        let scene = try board("q x^2+y^2=4 \"circle\"", "F -y,x \"wind\"", "f x^2 \"f\"")
        for id in ["q", "F", "f"] { XCTAssertFalse(scene.ink("@name " + id).isEmpty, id) }
    }

    func testANameGlidesAlongWithoutJumps() throws {
        let scene = try stageScene("@board plot \"A\" -1..4 -1..6\n@put h 0.01\n@put f x^2 \"f\"\n@put l 1+(2+h)*(x-1) \"line\"\n@move run h 3")
        let frames = (0 ... 90).compactMap { step -> CGRect? in
            guard let figure = scene.reel.frame(at: scene.length * Double(step) / 90).figure("l") else { return nil }
            return scene.room.points(PlotPainter().labelSpots(figure, scene.brush) ?? []).first.map { CGRect(origin: $0, size: .zero) }
        }
        XCTAssertEqual(frames.count, 91)
        for (first, second) in zip(frames, frames.dropFirst()) { XCTAssertLessThan(first.origin.distance(to: second.origin), 16) }
    }

    // MARK: - Moving

    /// Whatever moves, the last frame has the ink of the finished picture, and no frame is far from the one before.
    func testEveryPlayEndsOnTheStillInk() throws {
        let scene = try stageScene("""
        @board plot "A" -4..4 -3..3
        @put a 1 "a"
        @put f sin(a*x)/a "f"
        @put s area f 0..a*pi
        @put b bars f 0..pi 8
        @put q x^2+y^2=a*4 "q"
        @put F a*y,-x
        @put c a*cos(3t),sin(2t) 0..2pi dashed
        @move run a 2.5
        """)
        for id in scene.reel.movers where id != "a" {
            let (end, still) = (scene.reel.frame(at: scene.length).figure(id), scene.reel.still.figure(id))
            let marks = [end, still].map { figure in figure.flatMap { PlotPainter().marks($0, scene.brush) }?.map(\.bounds) }
            XCTAssertNotNil(marks[0], id)
            XCTAssertEqual(marks[0], marks[1], id)
        }
    }

    func testNothingTrembles() throws {
        let scene = try stageScene("@board plot \"A\" -4..4 -3..3\n@put a 1\n@put f sin(x)+a/1000\n@put q x^2+y^2=4+a/1000\n@move run a 0")
        for id in ["f", "q"] {
            let courses = [0.0, 0.3, 0.5, 0.8, 1].map { part -> [CGPoint] in
                scene.reel.frame(at: scene.length * part).figure(id).flatMap { PlotPainter().marks($0, scene.brush) }?.flatMap(\.course) ?? []
            }
            for (first, second) in zip(courses, courses.dropFirst()) {
                XCTAssertFalse(first.isEmpty)
                for point in stride(from: 0, to: first.count, by: 7).map({ first[$0] }) {
                    XCTAssertLessThan(try XCTUnwrap(zip(second, second.dropFirst()).map { point.distance(toPiece: $0, $1) }.min()), 0.3, id)
                }
            }
        }
    }
}

private extension InkMark {
    /// Words have a frame but no line, and are the only marks on the ground besides the dots without one.
    var isText: Bool { course.isEmpty && bounds.height < 40 }
}

private extension CGPoint {
    func distance(toPiece start: CGPoint, _ end: CGPoint) -> CGFloat {
        let (dx, dy) = (end.x - start.x, end.y - start.y), size = dx * dx + dy * dy
        let part = size > 0 ? max(0, min(1, ((x - start.x) * dx + (y - start.y) * dy) / size)) : 0
        return distance(to: CGPoint(x: start.x + dx * part, y: start.y + dy * part))
    }
}
