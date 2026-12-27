import Foundation
import simd

/// The lines that move with the plane: as many as it takes to fill the square, each of them long enough to leave it.
///
/// Unless a map is flat, it takes the plane onto all of the plane, and a picture with bare corners would say that it does not.
/// So the lines go as far as the square reaches when it is pulled back through the map. Where that puts them too close to tell
/// apart, only every second, fifth or tenth one is there in the end. The ones between them fade on the way.
struct PlaneGrid: Equatable, Sendable {
    struct Line: Equatable, Sendable {
        /// How many cells it is from the axis that runs beside it.
        let index: Int
        /// The same in units.
        let offset: Double
        /// How far it goes in both directions, in units.
        let far: Double
        let isUpright: Bool
        /// False for one that is only there at the start.
        let isKept: Bool

        /// Its two ends, where a map takes them.
        func ends(under map: simd_double2x2) -> (SIMD2<Double>, SIMD2<Double>) {
            isUpright ? (map * SIMD2(offset, -far), map * SIMD2(offset, far)) : (map * SIMD2(-far, offset), map * SIMD2(far, offset))
        }
    }

    private enum Metrics {
        /// The least distance between two lines at the end, in points. Closer together they are a gray smear.
        static let closest = 9.0
        /// The most lines on one side of an axis at the end.
        static let most = 40.0
        /// How far the lines go at least when the plane goes flat on the way, next to what is in sight at the start.
        static let roomy = 3.0
        static let moments = (0 ... 8).map { Double($0) / 8 }
        /// A smaller determinant counts as none on the way.
        static let flat = 1e-9
    }

    let lines: [Line]

    init(_ plane: PlaneFrame, for matrix: Matrix2, rank: Int) {
        let (map, reach) = (matrix.map, Self.reach(plane.reach, for: matrix, rank: rank))
        lines = [true, false].flatMap { isUpright in
            // All lines beside one axis have one direction, so the area of a cell gives the distance between them.
            let along = simd_length(isUpright ? map.columns.1 : map.columns.0)
            let gap = rank == 2 ? abs(map.determinant) / along * plane.step * plane.unit : .infinity
            let (wide, far) = isUpright ? (reach.x, reach.y) : (reach.y, reach.x)
            let every = Self.every(gap: gap, cells: wide / plane.step)
            let last = Int((wide / plane.step / Double(every)).rounded(.up)) * every
            let kept = stride(from: -last, through: last, by: every).map { ($0, true) }
            let inSight = Int(plane.reach / plane.step)
            let fading = (-inSight ... inSight).filter { !$0.isMultiple(of: every) }.map { ($0, false) }
            return (kept + fading).map { index, isKept in
                Line(index: index, offset: Double(index) * plane.step, far: far + plane.step, isUpright: isUpright, isKept: isKept)
            }
        }
    }

    /// Which lines stay: 1 for all of them, 2 for every second one, and so on.
    private static func every(gap: Double, cells: Double) -> Int {
        let steps = (0 ..< 16).lazy.flatMap { power in [1, 2, 5].map { $0 * pow(10, Double(power)) } }
        return Int(steps.first { gap * $0 >= Metrics.closest && cells / $0 <= Metrics.most } ?? 1e15)
    }

    /// How far to the sides and how far up the lines have to go, in units, to fill the square at the end and on the way there.
    private static func reach(_ reach: Double, for matrix: Matrix2, rank: Int) -> SIMD2<Double> {
        let motion = PlaneMotion(matrix)
        let needed = Metrics.moments.map { pulledBack(reach, through: motion.map(at: $0)) }
        // A plane that goes flat on the way would need lines without end just then. It narrows to a line instead, as one expects.
        let columns = simd_length(matrix.map.columns.0) + simd_length(matrix.map.columns.1)
        let flat = rank == 1 ? reach * 2.0.squareRoot() / columns : 0
        let last = rank == 2 ? pulledBack(reach, through: matrix.map) : SIMD2(repeating: flat)
        let limit = simd_max(last, SIMD2(repeating: reach * Metrics.roomy))
        return needed.reduce(last) { simd_max($0, simd_min($1, limit)) }
    }

    /// Half the width and half the height of what a map takes to the square.
    private static func pulledBack(_ reach: Double, through map: simd_double2x2) -> SIMD2<Double> {
        guard abs(map.determinant) > Metrics.flat else { return SIMD2(repeating: .infinity) }
        let back = map.inverse
        return (simd_abs(back.columns.0) + simd_abs(back.columns.1)) * reach
    }
}
