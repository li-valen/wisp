import Foundation
import simd

/// The lines that move with the plane: as many as it takes to fill the square, each of them long enough to leave it.
///
/// Unless a map is flat, it takes the plane onto all of the plane, and a picture with bare corners would say that it does not.
/// So the lines go as far as the square reaches when it is pulled back through the map. A map can also bring them too close
/// together to tell apart, or so far apart that none is left in sight. So the end has its own distance between two lines. Those
/// that are only there at the start fade on the way, and those that are only there at the end come in.
struct PlaneGrid: Equatable, Sendable {
    struct Line: Equatable, Sendable {
        /// Which axis runs beside it, and how many units away.
        let isUpright: Bool
        let offset: Int
        /// How far it goes in both directions, in units.
        let far: Double
        let isAtStart: Bool
        let isAtEnd: Bool

        /// Its two ends, where a map takes them.
        func ends(under map: simd_double2x2) -> (SIMD2<Double>, SIMD2<Double>) {
            let offset = Double(offset)
            return isUpright ? (map * SIMD2(offset, -far), map * SIMD2(offset, far)) : (map * SIMD2(-far, offset), map * SIMD2(far, offset))
        }

        /// How thick it is after a part of the way, from 0 to 1.
        func presence(at part: Double) -> Double { isAtStart && isAtEnd ? 1 : isAtStart ? 1 - part : part }
    }

    private enum Metrics {
        /// The least distance between two lines at the end, in points. Closer together they are a gray smear.
        static let closest = 12.0
        /// The most lines on one side of an axis at the end.
        static let most = 40.0
        /// How far the lines of the start go at most, next to what is in sight of them.
        static let roomy = 3.0
        static let moments = (0 ... 8).map { Double($0) / 8 }
        /// A smaller determinant counts as none.
        static let flat = 1e-12
        /// No line goes further, in units, or its place on the paper could not be worked out any more.
        static let farthest = 1e12
    }

    let lines: [Line]

    init(_ plane: PlaneFrame, for matrix: Matrix2, rank: Int) {
        let (map, step) = (matrix.map, Int(plane.step))
        let (start, end) = (Self.reachOnTheWay(plane.reach, for: matrix), Self.reachAtEnd(plane.reach, for: map, rank: rank))
        let far = simd_max(start, end) + plane.step
        lines = [true, false].flatMap { isUpright in
            // All lines beside one axis have one direction, so the area of a cell gives the distance between them.
            let gap = abs(map.determinant) / simd_length(isUpright ? map.columns.1 : map.columns.0) * plane.unit
            let side = isUpright ? 0 : 1
            // On a flat plane they all lie on each other, however many there are.
            let every = rank == 2 ? Self.every(gap: gap, for: end[side]) : max(step, Self.every(gap: .infinity, for: end[side]))
            let offsets = Self.offsets(every: step, upTo: start[side]).union(Self.offsets(every: every, upTo: end[side]))
            return offsets.sorted().map { offset in
                Line(
                    isUpright: isUpright, offset: offset, far: far[1 - side], isAtStart: offset.isMultiple(of: step),
                    isAtEnd: offset.isMultiple(of: every)
                )
            }
        }
    }

    /// Up to the first one that is not in sight any more.
    private static func offsets(every: Int, upTo reach: Double) -> Set<Int> {
        let last = Int((reach / Double(every)).rounded(.up)) * every
        return Set(stride(from: -last, through: last, by: every))
    }

    /// How many units there are between two lines at the end: 1, 2, 5, 10 and so on. `gap` is how far apart, in points, the map
    /// puts two lines that were one unit apart.
    private static func every(gap: Double, for wide: Double) -> Int {
        let steps = (0 ..< 16).lazy.flatMap { power in [1, 2, 5].map { $0 * pow(10, Double(power)) } }
        return Int(steps.first { gap * $0 >= Metrics.closest && wide / $0 <= Metrics.most } ?? 1e15)
    }

    /// How far to the sides and how far up the lines have to go, in units, to fill the square on the way. A plane that goes flat
    /// would need lines without end just then. It narrows to a line instead, as one expects.
    private static func reachOnTheWay(_ reach: Double, for matrix: Matrix2) -> SIMD2<Double> {
        let motion = PlaneMotion(matrix)
        let widest = SIMD2(repeating: reach * Metrics.roomy)
        return Metrics.moments.reduce(SIMD2(repeating: reach)) { simd_max($0, simd_min(pulledBack(reach, through: motion.map(at: $1)), widest)) }
    }

    /// The same for the end. A flat plane only has to fill its line.
    private static func reachAtEnd(_ reach: Double, for map: simd_double2x2, rank: Int) -> SIMD2<Double> {
        switch rank {
        case 2: pulledBack(reach, through: map)
        case 1: SIMD2(repeating: reach * 2.0.squareRoot() / (simd_length(map.columns.0) + simd_length(map.columns.1)))
        default: .zero
        }
    }

    /// Half the width and half the height of what a map takes to the square.
    private static func pulledBack(_ reach: Double, through map: simd_double2x2) -> SIMD2<Double> {
        let farthest = SIMD2(repeating: Metrics.farthest)
        guard abs(map.determinant) > Metrics.flat else { return farthest }
        let back = map.inverse
        return simd_min((simd_abs(back.columns.0) + simd_abs(back.columns.1)) * reach, farthest)
    }
}
