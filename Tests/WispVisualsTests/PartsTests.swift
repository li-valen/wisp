import CoreGraphics
import WispCanvas
import XCTest
@testable import WispVisuals

/// What a circle on a stage means.
final class PartsTests: XCTestCase {
    private func scene(_ answer: String) throws -> StageScene { StageScene(try reel(answer), painters: []) }

    func testEveryThingHasANameAndAPlace() throws {
        let scene = try scene("""
        @board plot "All" -1..3 -1..7
        @put f x^2 "x^2"
        @put h 0.5 "h"
        @put P 1,f(1) "P"
        @put s polygon 0,0 1,0 1,1 "half"
        @put F -y,x
        """)
        XCTAssertEqual(scene.parts.map(\.text), ["the curve f \"x^2\"", "the number h", "the dot P", "the polygon s \"half\""])
        for part in scene.parts {
            XCTAssertTrue(part.middles.contains { part.frame.insetBy(dx: -4, dy: -4).contains($0) }, part.id)
            XCTAssertTrue(CGRect(origin: .zero, size: scene.size).contains(part.frame), part.id)
        }
        let dot = try XCTUnwrap(scene.parts.first { $0.id == "P" })
        XCTAssertTrue(dot.middles.contains(scene.room.point(Spot(1, 1))))
    }

    /// A loop around a piece of a curve means the curve, wherever it is.
    func testACurveIsMeantAllAlong() throws {
        let scene = try scene("@board plot \"Curve\" -1..3 -1..7\n@put f x^2")
        let curve = try XCTUnwrap(scene.parts.first)
        for x in stride(from: -0.9, through: 2.5, by: 0.1) {
            let spot = scene.room.point(Spot(x, x * x))
            XCTAssertTrue(curve.middles.contains { hypot($0.x - spot.x, $0.y - spot.y) < 9 }, "\(x)")
        }
    }

    func testSaysWhichPieceOfTheBoardWasCircled() throws {
        let scene = try scene("@board plot \"Curve\" 0..4 0..8\n@put f x^2")
        let (corner, end) = (scene.room.point(Spot(0.8, 3)), scene.room.point(Spot(1.4, 2)))
        XCTAssertEqual(scene.words(forArea: CGRect(x: corner.x, y: corner.y, width: end.x - corner.x, height: end.y - corner.y)), "x from 0.8 to 1.4, y from 2 to 3")
    }
}
