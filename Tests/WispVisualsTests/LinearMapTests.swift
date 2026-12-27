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

    /// The plane may only go flat on the way when the map folds it over or flattens it.
    func testKeepsTheSideOfThePlaneIfItCan() {
        for map in maps {
            let sizes = (1 ..< 100).map { map.part(Double($0) / 100).determinant }
            if map.determinant > 1e-9 {
                XCTAssertTrue(sizes.allSatisfy { $0 > 0 }, "\(map)")
            } else if map.determinant < -1e-9 {
                XCTAssertEqual(zip(sizes, sizes.dropFirst()).filter { ($0 > 0) != ($1 > 0) }.count, 1, "\(map)")
            }
        }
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
