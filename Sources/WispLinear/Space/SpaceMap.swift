import Foundation
import simd
import WispVisuals

/// A place or a vector in space, with z pointing up.
typealias Place3 = SIMD3<Double>

/// A linear map of space, by its columns.
struct SpaceMap: Equatable, Sendable {
    /// Relative to the size of the map. Entries such as `cos(pi)` and `1/3` are never exact.
    static let nothing = 1e-9
    static let identity = SpaceMap(matrix_identity_double3x3)

    let matrix: simd_double3x3

    init(_ matrix: simd_double3x3) { self.matrix = matrix }
    init(rows: [[Double]]) { matrix = simd_double3x3(rows: rows.map { Place3($0[0], $0[1], $0[2]) }) }

    var columns: [Place3] { [matrix.columns.0, matrix.columns.1, matrix.columns.2] }
    /// The largest of its entries.
    var size: Double { columns.map { simd_reduce_max(simd_abs($0)) }.max() ?? 0 }

    func callAsFunction(_ place: Place3) -> Place3 { matrix * place }
    func after(_ first: SpaceMap) -> SpaceMap { SpaceMap(matrix * first.matrix) }
    func distance(to other: SpaceMap) -> Double { SpaceMap(matrix - other.matrix).size }

    // MARK: - What is lost and what is left

    /// Directions that end up at the origin. As many as it takes, and none when nothing is lost.
    var kernel: [Place3] {
        let (rows, pivots) = reduced
        return (0 ..< 3).filter { !pivots.contains($0) }.map { free in
            var way = Place3.zero
            way[free] = 1
            for (row, pivot) in pivots.enumerated() { way[pivot] = -rows[row][free] }
            return simd_normalize(way)
        }
    }

    /// Columns that all the others are made of.
    var image: [Place3] { reduced.pivots.map { columns[$0] } }

    /// The rows after elimination, and in which column each of them starts.
    private var reduced: (rows: [Place3], pivots: [Int]) {
        guard size > 0 else { return ([], []) }
        let rows = matrix.transpose
        var (left, pivots) = ([rows.columns.0, rows.columns.1, rows.columns.2].map { $0 / size }, [Int]())
        for column in 0 ..< 3 where pivots.count < 3 {
            let start = pivots.count
            guard let best = (start ..< 3).max(by: { abs(left[$0][column]) < abs(left[$1][column]) }), abs(left[best][column]) > Self.nothing else { continue }
            left.swapAt(start, best)
            left[start] /= left[start][column]
            for row in 0 ..< 3 where row != start { left[row] -= left[start] * left[row][column] }
            pivots.append(column)
        }
        return (left, pivots)
    }

    // MARK: - Whether it turns

    /// Whether only one line stays, or space makes half a turn around it. The same question that the plane asks.
    var isTurn: Bool {
        guard size > 0 else { return false }
        let matrix = matrix * (1 / size)
        let (first, second, third) = matrix.columns
        // The characteristic polynomial, x^3 + b x^2 + c x + d.
        let b = -(first.x + second.y + third.z)
        let c = first.x * second.y - second.x * first.y + first.x * third.z - third.x * first.z + second.y * third.z - third.y * second.z
        let d = -matrix.determinant
        let discriminant = b * b * c * c - 4 * c * c * c - 4 * b * b * b * d - 27 * d * d + 18 * b * c * d
        if discriminant < -1e-12 { return true }
        let spread = b * b - 3 * c
        guard discriminant < 1e-9, spread > 1e-6 else { return false }
        // Two equal factors. When they are negative, and a whole plane has them, that plane is turned around.
        let double = (9 * d - b * c) / (2 * spread)
        return double < -1e-6 && SpaceMap(matrix - matrix_identity_double3x3 * double).image.count == 1
    }
}

/// The way from "nothing done" to the whole map, by the law of Wisp's plane: straight when space keeps enough of its lines, and with a turn when it
/// does not, so that a rotation looks like one.
struct SpaceWay: Equatable, Sendable {
    private let axis: Place3
    private let angle: Double
    /// What the turn leaves over.
    private let rest: SpaceMap

    init(_ map: SpaceMap) {
        guard map.isTurn else {
            (axis, angle, rest) = (Place3(0, 0, 1), 0, map)
            return
        }
        let turn = Self.closestTurn(to: map)
        (axis, angle) = (turn.axis, turn.angle)
        rest = Self.turn(turn.axis, -turn.angle).after(map)
    }

    func map(at part: Double) -> SpaceMap {
        let mixed = SpaceMap(matrix_identity_double3x3 * (1 - part) + rest.matrix * part)
        return angle == 0 ? mixed : Self.turn(axis, angle * part).after(mixed)
    }

    private static func turn(_ axis: Place3, _ angle: Double) -> SpaceMap { SpaceMap(simd_double3x3(simd_quatd(angle: angle, axis: axis))) }

    /// The turn whose columns point most the way those of the map do. By the rule of Horn it is the main direction of a symmetric matrix.
    private static func closestTurn(to map: SpaceMap) -> (axis: Place3, angle: Double) {
        func entry(_ row: Int, _ column: Int) -> Double { map.columns[column][row] }
        let (xx, yy, zz) = (entry(0, 0), entry(1, 1), entry(2, 2))
        let (x, y, z) = (entry(2, 1) - entry(1, 2), entry(0, 2) - entry(2, 0), entry(1, 0) - entry(0, 1))
        let (xy, xz, yz) = (entry(0, 1) + entry(1, 0), entry(0, 2) + entry(2, 0), entry(1, 2) + entry(2, 1))
        let main = mainDirection(of: [
            [xx + yy + zz, x, y, z], [x, xx - yy - zz, xy, xz], [y, xy, yy - xx - zz, yz], [z, xz, yz, zz - xx - yy],
        ])
        let sign: Double = main[0] < 0 ? -1 : 1
        let way = Place3(main[1], main[2], main[3]) * sign
        let length = simd_length(way)
        guard length > 1e-12 else { return (Place3(0, 0, 1), 0) }
        return (way / length, 2 * atan2(length, main[0] * sign))
    }

    /// Of the largest eigenvalue, by the method of Jacobi: turn two directions at a time until nothing is left beside the diagonal.
    private static func mainDirection(of matrix: [[Double]]) -> [Double] {
        var (left, ways) = (matrix, (0 ..< 4).map { row in (0 ..< 4).map { $0 == row ? 1.0 : 0 } })
        for _ in 0 ..< 12 {
            for p in 0 ..< 3 { for q in p + 1 ..< 4 where abs(left[p][q]) > 1e-15 {
                let angle = 0.5 * atan2(2 * left[p][q], left[q][q] - left[p][p])
                let (c, s) = (cos(angle), sin(angle))
                for k in 0 ..< 4 { (left[k][p], left[k][q]) = (c * left[k][p] - s * left[k][q], s * left[k][p] + c * left[k][q]) }
                for k in 0 ..< 4 { (left[p][k], left[q][k]) = (c * left[p][k] - s * left[q][k], s * left[p][k] + c * left[q][k]) }
                for k in 0 ..< 4 { (ways[k][p], ways[k][q]) = (c * ways[k][p] - s * ways[k][q], s * ways[k][p] + c * ways[k][q]) }
            } }
        }
        let best = (0 ..< 4).max { left[$0][$0] < left[$1][$1] } ?? 0
        return ways.map { $0[best] }
    }
}
