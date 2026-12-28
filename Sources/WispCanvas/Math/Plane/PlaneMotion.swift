import Foundation
import simd

/// The way from "nothing done" to the whole map. A pure function of the matrix and of how much of the way is done.
///
/// With an eigenline each point goes straight to its image. Points on the line then stay on it all the way, which is what the
/// picture is there to show. Without any, the plane turns and stretches at the same time, so that a rotation looks like one and
/// nothing goes flat on the way. The same when every line that stays points back, as in half a turn: going straight would press the plane
/// flat, and that is how a map looks that turns it over.
public struct PlaneMotion: Sendable {
    private enum Way: Sendable {
        case straight(simd_double2x2)
        case turning(by: Double, stretch: simd_double2x2)
    }

    /// How long it takes, in seconds.
    public static let duration: TimeInterval = 1.6

    private let way: Way

    public init(_ matrix: Matrix2) {
        let map = matrix.map
        guard Self.isTurn(matrix.facts.eigen, map) else { way = .straight(map); return }
        // The turn that is closest to the map. What it leaves over only stretches, along two directions at a right angle.
        let angle = atan2(map[0, 1] - map[1, 0], map[0, 0] + map[1, 1])
        way = .turning(by: angle, stretch: Self.turn(-angle) * map)
    }

    private static func isTurn(_ eigen: MatrixFacts.Eigen, _ map: simd_double2x2) -> Bool {
        switch eigen {
        case .none: true
        // Both factors are negative when their product is not and their sum is.
        case .lines: map.determinant > 1e-9 * simd_length_squared(map.columns.0) && map[0, 0] + map[1, 1] < 0
        case let .every(factor): factor.value < 0
        }
    }

    /// The map after a part of the way, from 0 to 1.
    public func map(at part: Double) -> simd_double2x2 {
        switch way {
        case let .straight(map): return Self.mixed(map, part)
        case let .turning(angle, stretch): return Self.turn(angle * part) * Self.mixed(stretch, part)
        }
    }

    /// How much of the way is done at a moment from 0 to 1. Slow at both ends.
    public static func eased(_ moment: Double) -> Double {
        let moment = max(0, min(1, moment))
        return moment * moment * (3 - 2 * moment)
    }

    private static func mixed(_ map: simd_double2x2, _ part: Double) -> simd_double2x2 { (1 - part) * matrix_identity_double2x2 + part * map }

    private static func turn(_ angle: Double) -> simd_double2x2 {
        simd_double2x2(columns: ([cos(angle), sin(angle)], [-sin(angle), cos(angle)]))
    }
}
