import simd
import XCTest
@testable import WispCanvas

/// Which lines there are on a plane. Whatever the matrix is, they fill the square, and there are never too many.
final class PlaneGridTests: XCTestCase {
    private static let square = CGRect(x: 0, y: 0, width: 416, height: 416)

    private struct Case {
        let entries: String
        let matrix: Matrix2
        let plane: PlaneFrame
        let grid: PlaneGrid

        init(_ entries: String) throws {
            self.entries = entries
            matrix = try XCTUnwrap(Matrix2(entries), entries)
            plane = PlaneLayout.frame(PlaneGridTests.square, for: matrix, [])
            grid = PlaneGrid(plane, for: matrix, rank: matrix.facts.rank)
        }

        /// How many corners of the square lie on the part of the plane that has lines, after a part of the way.
        func coveredCorners(at part: Double, tolerance: Double = 1e-6) -> Int {
            let back = PlaneMotion(matrix).map(at: part).inverse
            let lines = grid.lines.filter { $0.presence(at: part) > 0 }
            return [SIMD2(1.0, 1), [1, -1], [-1, 1], [-1, -1]].filter { corner in
                let place = back * (corner * plane.reach)
                return [true, false].allSatisfy { isUpright in
                    let (across, along) = isUpright ? (place.x, place.y) : (place.y, place.x)
                    let beside = lines.filter { $0.isUpright == isUpright && $0.far >= abs(along) - tolerance }.map { Double($0.offset) }
                    return (beside.min() ?? 0) <= across + tolerance && (beside.max() ?? 0) >= across - tolerance
                }
            }.count
        }

        /// The distance on the paper between two lines that lie beside each other at the end.
        func gap(isUpright: Bool) -> Double {
            let offsets = grid.lines.filter { $0.isUpright == isUpright && $0.isAtEnd }.map(\.offset).sorted()
            guard offsets.count > 1 else { return .infinity }
            let along = isUpright ? matrix.map.columns.1 : matrix.map.columns.0
            return Double(offsets[1] - offsets[0]) * abs(matrix.map.determinant) / simd_length(along) * plane.unit
        }
    }

    /// Every matrix with small whole numbers that can be undone, some six thousand.
    func testAllMapsThatCanBeUndoneReachAllFourCorners() throws {
        var count = 0
        for number in 0 ..< 9 * 9 * 9 * 9 {
            let entries = [729, 81, 9, 1].map { number / $0 % 9 - 4 }
            guard entries[0] * entries[3] != entries[1] * entries[2] else { continue }
            let item = try Case(entries.map(String.init).joined(separator: " "))
            count += 1
            XCTAssertEqual(item.coveredCorners(at: 1), 4, item.entries)
            for isUpright in [true, false] { XCTAssertGreaterThan(item.gap(isUpright: isUpright), 11.9, item.entries) }
        }
        XCTAssertGreaterThan(count, 5_500)
    }

    func testTurningMapsReachTheCornersAllTheWay() throws {
        for entries in ["0 -1 1 0", "-1 0 0 -1", "1 -1 1 1", "0 1 -1 0", "3/5 -4/5 4/5 3/5", "0 -5 1/5 0", "1 1 0 1", "2 1 1 3", "-3 0 0 -3"] {
            let item = try Case(entries)
            for part in stride(from: 0.0, through: 1, by: 0.125) { XCTAssertEqual(item.coveredCorners(at: part), 4, "\(entries) at \(part)") }
        }
    }

    func testStartsAsAnEvenGridOverTheWholeSquare() throws {
        for entries in ["2 5 1 3", "1/20 0 0 1/20", "20 20 20 -20", "1 1 1 1", "0 0 0 0", "12 0 3 12"] {
            let item = try Case(entries)
            XCTAssertEqual(item.coveredCorners(at: 0), 4, entries)
            let step = Int(item.plane.step)
            let seen = item.grid.lines.filter { $0.isUpright && $0.presence(at: 0) > 0 && Double(abs($0.offset)) <= item.plane.reach }.map(\.offset)
            let last = Int(item.plane.reach / item.plane.step) * step
            XCTAssertEqual(seen, Array(stride(from: -last, through: last, by: step)), entries)
        }
    }

    /// Entries that nearly make a map flat, or shrink everything to a dot, must not take a line for every unit.
    func testThereAreNeverTooManyLines() throws {
        var random = ParserTestRandom(state: 31)
        let odd = [
            "1/9999 0 0 1/9999", "1 9998/9999 9998/9999 9997/9999", "20 19.999999 19.999999 19.999998", "1 0.999999 0.999999 0.999999", "20 0 0 1/9999",
            "9973/9967 9949/9941 9931/9929 9923/9907", "1/9999 1/9999 1/9999 1/9999", "0 0 0 1/9999", "0 0 0 0",
        ]
        let more = (0 ..< 60).map { _ in (0 ..< 4).map { _ in "\(Int.random(in: -99 ... 99, using: &random))/\(Int.random(in: 5 ... 99, using: &random))" }.joined(separator: " ") }
        for entries in odd + more {
            let item = try Case(entries)
            XCTAssertLessThan(item.grid.lines.count, 340, entries)
            XCTAssertTrue(item.grid.lines.allSatisfy { $0.far.isFinite && $0.far > item.plane.reach }, entries)
            for part in [0, 0.5, 1] {
                let paths = PlaneInk.gridPaths(strokes(item.grid), PlaneMotion(item.matrix).map(at: part), item.plane, part: part)
                for path in [paths.cells, paths.axes] where !path.isEmpty {
                    XCTAssertTrue(Self.square.insetBy(dx: -4, dy: -4).contains(path.boundingBoxOfPath), "\(entries) at \(part): \(path.boundingBoxOfPath)")
                }
            }
            // Nearer to flat than this, the way back is lost in the rounding.
            if abs(item.matrix.map.determinant) > 1e-9 { XCTAssertEqual(item.coveredCorners(at: 1, tolerance: 1e-3 * item.plane.reach), 4, entries) }
        }
    }

    /// All with the same one, which saves most of the time.
    private func strokes(_ grid: PlaneGrid) -> [PlaneInk.GridLine] {
        let stroke = PlaneStroke(line: 900, sight: 416, weight: 1, seed: "a")
        return grid.lines.map { ($0, stroke) }
    }

    func testALineOfAnyLengthTakesFewPointsAndLooksDrawnAtBothEnds() {
        let frame = CGRect(x: -200, y: -200, width: 400, height: 400)
        for length in [400.0, 4_000, 400_000, 1e12] {
            let stroke = PlaneStroke(line: length, sight: 400, weight: 1.2, wobble: 1.1, seed: "line")
            for shrink in [1, 400 / length] {
                let path = CGMutablePath()
                let end = CGPoint(x: length / 2 * shrink, y: 0)
                stroke.add(to: path, from: end * -1, to: end, within: frame)
                let box = path.boundingBoxOfPath
                XCTAssertEqual(box.width, 400, accuracy: 0.5, "\(length) by \(shrink)")
                XCTAssertGreaterThan(box.height, 1, "it has a width")
                XCTAssertLessThan(box.height, 6, "it does not stray")
            }
        }
    }
}
