import XCTest
@testable import WispVisuals

final class LinearMapTests: XCTestCase {
    private var maps: [LinearMap] {
        var random = SeededRandom(seed: 3)
        let some = (0 ..< 400).map { _ in
            LinearMap(.random(in: -3 ... 3, using: &random), .random(in: -3 ... 3, using: &random), .random(in: -3 ... 3, using: &random), .random(in: -3 ... 3, using: &random))
        }
        return some + [.identity, .turn(.pi / 2), .turn(3), LinearMap(-1, 0, 0, -1), LinearMap(1, 1, 0, 1), LinearMap(0, 1, 1, 0), LinearMap(0.5, 0.5, 0.5, 0.5), LinearMap(0, 0, 0, 0), LinearMap(-2, 1, 0, -2)]
    }

    private func distance(_ first: LinearMap, _ second: LinearMap) -> Double {
        max(abs(first.a - second.a), abs(first.b - second.b), abs(first.c - second.c), abs(first.d - second.d))
    }

    func testTheWayStartsAtNothingAndEndsAtTheMap() {
        for map in maps {
            XCTAssertEqual(map.part(0), .identity)
            XCTAssertEqual(map.part(1), map)
            XCTAssertLessThan(distance(map.part(1e-7), .identity), 1e-5, "\(map)")
            XCTAssertLessThan(distance(map.part(1 - 1e-7), map), 1e-5, "\(map)")
        }
    }

    /// A map without a line that stays turns the paper, and that never goes flat on the way.
    func testWhatTurnsNeverGoesFlat() {
        let turning = maps.filter { $0.trace * $0.trace < 4 * $0.determinant - 1e-6 }
        XCTAssertGreaterThan(turning.count, 50)
        for map in turning { XCTAssertTrue((1 ..< 100).allSatisfy { map.part(Double($0) / 100).determinant > 0 }, "\(map)") }
    }

    /// With two lines that point back, going straight would press the plane flat twice, which is how a map looks that turns it over.
    func testTwoNegativeFactorsAreHalfATurn() {
        for map in [LinearMap(-2, 0, 0, -1), LinearMap(-2, 1, 0, -1), LinearMap(-1, 1, 0, -1), LinearMap(-3, 1, 1, -2)] {
            XCTAssertTrue((0 ... 100).allSatisfy { map.part(Double($0) / 100).determinant > 0.5 }, "\(map)")
        }
        // One that turns the plane over has to go through flat.
        XCTAssertTrue((0 ... 100).contains { abs(LinearMap(-2, 0, 0, 1).part(Double($0) / 100).determinant) < 0.05 })
    }

    /// `cos(pi)` and `sin(pi)` are not exactly -1 and 0, and half a turn must not be squeezed through the origin because of that.
    func testAHalfTurnFromFormulasTurns() throws {
        let reel = try reel("@board grid \"Half\" -2..2 -2..2\n@put a pi\n@put u arrow 1,0\n@put R matrix cos(a),-sin(a) sin(a),cos(a)\n@move apply R")
        guard case let .arrow(_, tip)? = reel.frame(at: reel.length / 2).figure("u")?.form else { return XCTFail("no arrow") }
        assertEqual(tip, Spot(0, 1), accuracy: 1e-6)
    }

    func testARotationKeepsLengthsAllTheWay() {
        for part in stride(from: 0.0, through: 1, by: 0.1) {
            XCTAssertEqual(LinearMap.turn(2).part(part)(Spot(3, 4)).length, 5, accuracy: 1e-9)
            XCTAssertEqual(LinearMap(-1, 0, 0, -1).part(part)(Spot(3, 4)).length, 5, accuracy: 1e-9)
        }
    }

    func testAShearMovesPointsStraightAcross() {
        for part in stride(from: 0.0, through: 1, by: 0.25) { assertEqual(LinearMap(1, 1, 0, 1).part(part)(Spot(0, 1)), Spot(part, 1)) }
    }

    func testMapsFollowEachOtherFromRightToLeft() {
        let (first, second) = (LinearMap(1, 2, 3, 4), LinearMap(0, 1, -1, 2))
        assertEqual(second.after(first)(Spot(5, 6)), second(first(Spot(5, 6))))
        XCTAssertEqual(second.after(first).determinant, second.determinant * first.determinant, accuracy: 1e-12)
    }
}
