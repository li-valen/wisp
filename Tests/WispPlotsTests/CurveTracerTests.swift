import CoreGraphics
import WispVisuals
import XCTest
@testable import WispPlots

final class CurveTracerTests: XCTestCase {
    private func pieces(_ formula: String, file: StaticString = #filePath, line: UInt = #line) throws -> (TracedCurve, StageScene) {
        let scene = try board("f " + formula, file: file, line: line)
        return (try scene.traced("f", file: file, line: line), scene)
    }

    func testASmoothCurveIsOnePieceAndExact() throws {
        for formula in ["sin(3x)", "x^2", "exp(x)", "abs(x)", "atan(40x)", "cbrt(x)", "sin(12x)*2"] {
            let (curve, scene) = try pieces(formula)
            XCTAssertEqual(curve.pieces.count, 1, formula)
            XCTAssertTrue(curve.rings.isEmpty && curve.stops.isEmpty, formula)
            guard case let .graph(graph)? = scene.reel.still.figure("f")?.form else { return XCTFail(formula) }
            // Halfway between two points the straight line is still on the curve.
            for (from, to) in zip(curve.pieces[0], curve.pieces[0].dropFirst()) where scene.room.area.contains(from) && scene.room.area.contains(to) {
                let middle = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
                let real = scene.room.point(Spot(scene.room.spot(middle).x, graph.height(at: scene.room.spot(middle).x)))
                let steep = max(1, abs(to.y - from.y) / max(to.x - from.x, 1e-9))
                XCTAssertLessThan(abs(real.y - middle.y) / steep, 0.35, "\(formula) at \(scene.room.spot(middle))")
            }
        }
    }

    func testAPoleLeavesAGapAndBothSidesGoOffThePaper() throws {
        let (hyperbola, scene) = try pieces("1/x")
        XCTAssertEqual(hyperbola.pieces.count, 2)
        XCTAssertGreaterThan(try XCTUnwrap(hyperbola.pieces[0].last).y, scene.room.reach.maxY)
        XCTAssertLessThan(try XCTUnwrap(hyperbola.pieces[1].first).y, scene.room.reach.minY)
        XCTAssertTrue(hyperbola.rings.isEmpty)
        // Three poles from -4 to 4: two of the tangent, and none is joined by a line across the paper.
        for (formula, count) in [("tan(x) -4..4", 3), ("1/(x^2-1)", 3), ("1/(x-0.123456)", 2), ("tan(2x+0.3) -4..4", 6)] {
            let (curve, scene) = try pieces(formula)
            XCTAssertEqual(curve.pieces.count, count, formula)
            for piece in curve.pieces {
                for (from, to) in zip(piece, piece.dropFirst()) where from.y < scene.room.area.minY { XCTAssertLessThan(to.y, scene.room.area.maxY, formula) }
            }
        }
    }

    func testALogarithmReachesTheEdgeOfThePaper() throws {
        let (curve, scene) = try pieces("ln(x)")
        XCTAssertEqual(curve.pieces.count, 1)
        XCTAssertGreaterThan(try XCTUnwrap(curve.pieces[0].first).y, scene.room.reach.maxY)
        let (both, _) = try pieces("ln(abs(x))")
        XCTAssertEqual(both.pieces.count, 2)
        XCTAssertTrue(both.pieces.allSatisfy { max($0[0].y, $0[$0.count - 1].y) > scene.room.reach.maxY })
    }

    func testACurveStartsWhereItsValuesStart() throws {
        let (root, scene) = try pieces("sqrt(x-0.3337)")
        let start = scene.room.spot(try XCTUnwrap(root.pieces.first?.first))
        XCTAssertEqual(start.x, 0.3337, accuracy: 1e-6)
        XCTAssertEqual(start.y, 0, accuracy: 1e-2)
        let (arc, _) = try pieces("sqrt(2-x^2)")
        XCTAssertEqual(scene.room.spot(arc.pieces[0][arc.pieces[0].count - 1]).x, 2.0.squareRoot(), accuracy: 1e-6)
    }

    func testAJumpHasOneOpenAndOneClosedEnd() throws {
        let (steps, scene) = try pieces("floor(x) -1.5..1.5")
        XCTAssertEqual(steps.pieces.count, 4)
        XCTAssertEqual(steps.rings.map { scene.room.spot($0).rounded }, [Spot(-1, -2), Spot(0, -1), Spot(1, 0)])
        XCTAssertEqual(steps.stops.map { scene.room.spot($0).rounded }, [Spot(-1, -1), Spot(0, 0), Spot(1, 1)])
        // The sign of zero is zero, on neither of the two sides.
        let (sign, _) = try pieces("sign(x)")
        XCTAssertEqual(sign.rings.map { scene.room.spot($0).rounded }, [Spot(0, -1), Spot(0, 1)])
        XCTAssertEqual(sign.stops.map { scene.room.spot($0).rounded }, [Spot(0, 0)])
        // No value at all at the jump.
        let (undefined, _) = try pieces("abs(x)/x")
        XCTAssertEqual(undefined.rings.count, 2)
        XCTAssertTrue(undefined.stops.isEmpty)
    }

    func testAMissingPointIsAHole() throws {
        for (formula, spot) in [("sin(x)/x", Spot(0, 1)), ("(x^2-1)/(x-1)", Spot(1, 2)), ("(1-cos(x))/x^2", Spot(0, 0.5)), ("((1+x)^2-1)/x", Spot(0, 2)), ("(x-0.3)/(x-0.3)", Spot(0.3, 1))] {
            let (curve, scene) = try pieces(formula)
            XCTAssertEqual(curve.pieces.count, 2, formula)
            XCTAssertEqual(curve.rings.count, 1, formula)
            guard let ring = curve.rings.first.map(scene.room.spot) else { continue }
            XCTAssertEqual(ring.x, spot.x, accuracy: 1e-3, formula)
            XCTAssertEqual(ring.y, spot.y, accuracy: 1e-2, formula)
        }
    }

    func testAPathIsTracedToItsEnds() throws {
        let scene = try board("c 2cos(t),2sin(t) 0..2pi", "s tan(t),1 -1.5..4", "r cos(t),sin(t) pi..0", "w 0.02t*cos(9t),0.02t*sin(9t) 0..40")
        let circle = try scene.traced("c")
        XCTAssertEqual(circle.pieces.count, 1)
        XCTAssertTrue(circle.pieces[0].allSatisfy { abs(scene.room.spot($0).length - 2) < 1e-9 })
        XCTAssertTrue(circle.isClosed)
        XCTAssertEqual(try scene.traced("s").pieces.count, 2)
        // From pi to 0 the pen starts on the left.
        XCTAssertEqual(scene.room.spot(try XCTUnwrap(scene.traced("r").pieces[0].first)).x, -1, accuracy: 1e-9)
        let spiral = try scene.traced("w")
        XCTAssertEqual(spiral.pieces.count, 1)
        XCTAssertLessThan(spiral.pieces[0].count, CurveTracer.mostSamples + 1)
    }

    func testWildCurvesStayCheap() throws {
        for formula in ["sin(1/x)", "sin(300x)", "tan(40x)", "floor(30x)", "x*sin(1/x^3)"] {
            let (curve, _) = try pieces(formula)
            XCTAssertLessThan(curve.pieces.reduce(0) { $0 + $1.count }, CurveTracer.mostSamples * 2, formula)
        }
        XCTAssertTrue(try pieces("sin(1/x)").0.rings.isEmpty, "it has no limit at zero")
        let (steps, _) = try pieces("floor(9x)")
        XCTAssertTrue(steps.rings.isEmpty, "so many little rings would hide the steps")
    }

    func testAMovedCurveIsCarried() throws {
        let scene = try stageScene("@board grid \"A\" -4..4 -3..3\n@put f x^2\n@put T matrix 1,1 0,1")
        let curve = try scene.traced("f")
        XCTAssertEqual(curve.pieces.count, 1)
        XCTAssertTrue(curve.pieces[0].allSatisfy { let spot = scene.room.spot($0); return abs(pow(spot.x - spot.y, 2) - spot.y) < 1e-6 })
    }
}

private extension Spot {
    var rounded: Spot { Spot((x * 1000).rounded() / 1000 + 0, (y * 1000).rounded() / 1000 + 0) }
}
