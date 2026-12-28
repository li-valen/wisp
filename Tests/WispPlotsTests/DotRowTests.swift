import CoreGraphics
import WispCanvas
import XCTest
@testable import WispPlots
@testable import WispVisuals

final class DotRowTests: XCTestCase {
    private func dots(_ scene: StageScene, _ id: String, at time: Double = .infinity) -> [Spot] {
        switch scene.reel.frame(at: time).figure(id)?.form {
        case let .graph(graph)? where graph.isCounted: return PlotSpots.terms(of: graph, in: scene.room)
        case let .trail(trail)? where trail.isCounted: return PlotSpots.terms(of: trail)
        default: return []
        }
    }

    func testAFormulaInAWholeNumberIsARowOfDots() throws {
        let scene = try stageScene("@board plot \"A\" 0..9 0..1\n@put a 1/n 1..20\n@put s sum(k,1,n,1/2^k) 1..4\n@put b a(3)")
        XCTAssertEqual(dots(scene, "a"), (1 ... 9).map { Spot(Double($0), 1 / Double($0)) })
        XCTAssertEqual(dots(scene, "s").map(\.y), [0.5, 0.75, 0.875, 0.9375])
        guard case let .number(third)? = scene.reel.still.figure("b")?.form else { return XCTFail("a(3) is no number") }
        XCTAssertEqual(third, 1.0 / 3)
        XCTAssertFalse(scene.ink("a").isEmpty)
    }

    func testTwoCoordinatesAreDotsAnywhere() throws {
        let scene = try board("r cos(2pi*k/5),sin(2pi*k/5) 0..4")
        XCTAssertEqual(dots(scene, "r").count, 5)
        XCTAssertTrue(dots(scene, "r").allSatisfy { abs($0.length - 1) < 1e-12 })
    }

    func testItCountsAlsoWhenTheBoardHasANumberOfThatName() throws {
        let scene = try stageScene("@board plot \"A\" 0..9 0..3\n@put n 5 \"n\"\n@put a (1+1/n)^n 1..8\n@put P n,a(n)\n@put f x^n 0..1\n@move run n 1")
        XCTAssertEqual(dots(scene, "a").count, 8)
        XCTAssertEqual(dots(scene, "a", at: 0.5), dots(scene, "a"))
        guard case let .dot(spot)? = scene.reel.still.figure("P")?.form, case let .graph(curve)? = scene.reel.still.figure("f")?.form else { return XCTFail("no dot") }
        XCTAssertEqual(spot, Spot(5, pow(1.2, 5)))
        XCTAssertFalse(curve.isCounted)
    }

    func testDotsWithoutAValueAreLeftOutAndThereAreNeverTooMany() throws {
        let scene = try stageScene("@board plot \"A\" -3..900 0..1\n@put a 1/n -3..3\n@put b 1/n 1..900")
        XCTAssertEqual(dots(scene, "a").map(\.x), [-3, -2, -1, 1, 2, 3])
        XCTAssertLessThan(dots(scene, "b").count, 1002)
    }

    func testThePenSetsOneAfterTheOther() throws {
        let scene = try stageScene("@board plot \"A\" 0..10 0..1\n@put a 1/n 1..10\n@move trace a")
        let half = try XCTUnwrap(scene.reel.frame(at: scene.length / 2).figure("a"))
        let ink = try XCTUnwrap(PlotPainter().marks(half, scene.brush)?.last)
        XCTAssertEqual(ink.bounds.maxX, scene.room.point(Spot(5, 0)).x, accuracy: 5)
    }
}
