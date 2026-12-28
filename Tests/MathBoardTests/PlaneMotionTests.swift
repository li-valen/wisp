import simd
import XCTest
@testable import WispCanvas

/// The way from "nothing done" to the whole map.
final class PlaneMotionTests: XCTestCase {
    private static let moments = (0 ... 20).map { Double($0) / 20 }

    private func random(_ random: inout ParserTestRandom) throws -> Matrix2 {
        let entries = (0 ..< 4).map { _ in "\(Int.random(in: -200 ... 200, using: &random))/10" }.joined(separator: " ")
        return try XCTUnwrap(Matrix2(entries), entries)
    }

    func testStartsWithNothingDoneAndEndsAtTheImage() throws {
        var source = ParserTestRandom(state: 3)
        for _ in 0 ..< 500 {
            let matrix = try random(&source)
            let motion = PlaneMotion(matrix)
            for x in -5 ... 5 {
                for y in -5 ... 5 {
                    let point = SIMD2(Double(x), Double(y))
                    XCTAssertLessThan(simd_distance(motion.map(at: 0) * point, point), 0.001)
                    XCTAssertLessThan(simd_distance(motion.map(at: 1) * point, matrix.map * point), 0.001)
                }
            }
        }
    }

    func testPointsOnAnEigenlineStayOnItAllTheWay() throws {
        var source = ParserTestRandom(state: 11)
        var count = 0
        while count < 1_000 {
            let matrix = try random(&source)
            // With two factors below zero the plane turns, see below.
            guard !matrix.facts.eigenlines.isEmpty, !Self.pointsBack(matrix) else { continue }
            count += 1
            let motion = PlaneMotion(matrix)
            for line in matrix.facts.eigenlines {
                for moment in Self.moments {
                    for distance in [-3.0, 0.5, 4] {
                        let place = motion.map(at: PlaneMotion.eased(moment)) * (line.direction * distance)
                        let away = place.x * line.direction.y - place.y * line.direction.x
                        XCTAssertEqual(away, 0, accuracy: 1e-6, "\(matrix) at \(moment)")
                    }
                }
            }
        }
    }

    func testARotationKeepsLengthsAtEveryMoment() throws {
        for entries in ["0 -1 1 0", "0 1 -1 0", "3/5 -4/5 4/5 3/5", "-5/13 -12/13 12/13 -5/13"] {
            let motion = PlaneMotion(try XCTUnwrap(Matrix2(entries)))
            for moment in Self.moments {
                for point in [SIMD2(1.0, 0), [0, 1], [2, -3]] {
                    XCTAssertEqual(simd_length(motion.map(at: PlaneMotion.eased(moment)) * point), simd_length(point), accuracy: 1e-9, entries)
                }
            }
            let half = motion.map(at: 0.5) * SIMD2(1, 0), whole = motion.map(at: 1) * SIMD2(1, 0)
            XCTAssertEqual(abs(atan2(half.y, half.x)) * 2, abs(atan2(whole.y, whole.x)), accuracy: 1e-9, "half way is half the angle")
        }
    }

    /// Every line stays, but none is drawn, and going straight would squeeze the plane through the origin.
    func testHalfATurnTurns() throws {
        for (entries, factor) in [("-1 0 0 -1", 1.0), ("-2 0 0 -2", 2), ("-1/3 0 0 -1/3", 1.0 / 3)] {
            let motion = PlaneMotion(try XCTUnwrap(Matrix2(entries)))
            for part in Self.moments {
                let place = motion.map(at: part) * SIMD2(1, 0)
                XCTAssertEqual(simd_length(place), 1 + (factor - 1) * part, accuracy: 1e-9, "\(entries) at \(part)")
                XCTAssertEqual(abs(atan2(place.y, place.x)), .pi * part, accuracy: 1e-9, "\(entries) at \(part)")
            }
        }
        let growing = PlaneMotion(try XCTUnwrap(Matrix2("2 0 0 2"))).map(at: 0.5) * SIMD2(1, 0)
        XCTAssertEqual(growing, [1.5, 0], "and a plane that only grows does not")
    }

    private static func pointsBack(_ matrix: Matrix2) -> Bool { matrix.map.determinant > 1e-9 && matrix.map[0, 0] + matrix.map[1, 1] < 0 }

    /// Two lines that stay and both point back are half a turn. Going straight, the plane would go flat twice, as if it was turned over.
    func testTwoFactorsBelowZeroNeverGoFlat() throws {
        for entries in ["-2 0 0 -1", "-2 1 0 -1", "-1 1 0 -1", "-3 1 1 -2"] {
            let matrix = try XCTUnwrap(Matrix2(entries)), motion = PlaneMotion(matrix)
            XCTAssertTrue(Self.pointsBack(matrix), entries)
            for part in Self.moments { XCTAssertGreaterThan(motion.map(at: part).determinant, 0.5, "\(entries) at \(part)") }
        }
    }

    func testAPlaneThatTurnsNeverGoesFlatOnTheWay() throws {
        var source = ParserTestRandom(state: 5)
        for _ in 0 ..< 1_000 {
            let matrix = try random(&source)
            guard case .none = matrix.facts.eigen else { continue }
            for moment in Self.moments { XCTAssertGreaterThan(PlaneMotion(matrix).map(at: moment).determinant, 0) }
        }
    }

    func testIsSlowAtBothEnds() {
        XCTAssertEqual(PlaneMotion.eased(0), 0)
        XCTAssertEqual(PlaneMotion.eased(0.5), 0.5)
        XCTAssertEqual(PlaneMotion.eased(1), 1)
        XCTAssertLessThan(PlaneMotion.eased(0.05), 0.01)
        XCTAssertGreaterThan(PlaneMotion.eased(0.95), 0.99)
        for (a, b) in zip(Self.moments, Self.moments.dropFirst()) { XCTAssertLessThan(PlaneMotion.eased(a), PlaneMotion.eased(b)) }
        XCTAssertEqual([PlaneMotion.eased(-1), PlaneMotion.eased(2)], [0, 1])
    }
}
