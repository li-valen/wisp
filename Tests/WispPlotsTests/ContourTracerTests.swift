import CoreGraphics
import WispVisuals
import XCTest
@testable import WispPlots

final class ContourTracerTests: XCTestCase {
    private func contour(_ equation: String, file: StaticString = #filePath, line: UInt = #line) throws -> (curve: TracedCurve, room: StageRoom, value: (Spot) -> Double) {
        let scene = try board("q " + equation, file: file, line: line)
        guard case let .contour(formula)? = scene.reel.still.figure("q")?.form else { throw NoCurve() }
        return (ContourTracer(formula, in: scene.room).trace(), scene.room, { formula.value(at: $0) })
    }

    func testEveryPointIsOnTheCurve() throws {
        for (equation, count) in [("x^2+y^2=4", 1), ("x*y=1", 2), ("x^2/4+y^2=1", 1), ("y^2=x^3-x", 2), ("sin(x)=y^2-1", 0), ("x=1.5", 1), ("abs(x)+abs(y)=2", 1), ("x+2y=3", 1)] {
            let (curve, room, value) = try contour(equation)
            if count > 0 { XCTAssertEqual(curve.pieces.count, count, equation) }
            XCTAssertFalse(curve.pieces.isEmpty, equation)
            for point in curve.pieces.joined() {
                let spot = room.spot(point)
                // The value a point further on tells how far away the curve is.
                let slope = [CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1)].map { abs(value(room.spot(CGPoint(x: point.x + $0.dx, y: point.y + $0.dy))) - value(spot)) }.max() ?? 1
                XCTAssertLessThan(abs(value(spot)) / max(slope, 1e-9), 0.25, "\(equation) at \(spot)")
            }
        }
    }

    func testACircleIsOneRingThatStartsOnTheRight() throws {
        let (curve, room, _) = try contour("x^2+y^2=4")
        XCTAssertTrue(curve.isClosed)
        assertClose(room.spot(curve.pieces[0][0]), Spot(2, 0), 0.05)
        let lengths = zip(curve.pieces[0], curve.pieces[0].dropFirst()).map { $0.distance(to: $1) }
        XCTAssertLessThan(try XCTUnwrap(lengths.max()), 14)
    }

    /// Wherever the corner lies in the net that the tracer throws over the paper.
    func testCornersAreSharp() throws {
        for size in stride(from: 1.2, to: 2.6, by: 0.11) {
            for (equation, corners) in [
                ("abs(x)+abs(y)=\(size)", [Spot(size, 0), Spot(0, size), Spot(-size, 0), Spot(0, -size)]),
                ("max(abs(x),abs(y))=\(size)", [Spot(size, size), Spot(-size, size), Spot(-size, -size), Spot(size, -size)]),
            ] {
                let (curve, room, _) = try contour(equation)
                XCTAssertEqual(curve.pieces.count, 1, equation)
                for corner in corners {
                    XCTAssertLessThan(try XCTUnwrap(curve.pieces[0].map { $0.distance(to: room.point(corner)) }.min()), 1.5, "\(equation) \(corner)")
                }
            }
        }
    }

    func testAPoleIsNoZero() throws {
        let (curve, room, _) = try contour("1/x=y^0*0.5")
        XCTAssertEqual(curve.pieces.count, 1)
        XCTAssertTrue(curve.pieces[0].allSatisfy { abs(room.spot($0).x - 2) < 0.01 })
    }

    func testItRunsToTheEndOfTheValues() throws {
        let (curve, room, _) = try contour("sqrt(x)+sqrt(y)=1.5")
        XCTAssertEqual(curve.pieces.count, 1)
        let ends = [curve.pieces[0][0], curve.pieces[0][curve.pieces[0].count - 1]].map(room.spot)
        XCTAssertLessThan(ends[0].x, 0.02)
        XCTAssertLessThan(ends[1].y, 0.02)
    }

    func testAnEquationWithoutSolutionsIsEmpty() throws { XCTAssertTrue(try contour("x^2+y^2=-1").curve.pieces.isEmpty) }
}

func assertClose(_ first: Spot, _ second: Spot, _ accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertLessThan(first.distance(to: second), accuracy, "\(first) is not \(second)", file: file, line: line)
}
