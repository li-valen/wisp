import CoreGraphics
import WispCanvas
import WispVisuals

/// The lines of squared paper where a map has taken them, as Wisp's plane shows them: to the edge of the paper, and never so many that they smear.
///
/// A painter only knows the map of this moment and not where it is going. So everything here follows from that map alone, and gently: lines that
/// get too close to their neighbours grow thin and go, first the ones, then the fives, then the tens.
struct MovedGrid: Equatable {
    struct Line: Equatable {
        /// Which axis runs beside it, and how many steps away.
        let isUpright: Bool
        let offset: Int
        /// Its ends before the map. They are the same at every moment, or the hand of the pen would slide along the line.
        let from: Spot, to: Spot
        /// Next to its usual weight.
        let thickness: CGFloat
    }

    private enum Metrics {
        /// Lines closer than the first of these, in points, are gone, and at the second they have their full weight.
        static let close = 11.0, clear = 22.0
        /// The paper is full of squares until a map squeezes it to this part in one direction. From there on they narrow to a line, or to a
        /// point, as one expects of a plane that goes flat.
        static let squeezed = 0.06
        static let last = 1e9
    }

    let lines: [Line]

    init(_ map: LinearMap, in room: StageRoom) {
        let corners = Self.corners(of: room)
        let limit = (corners.map(\.length).max() ?? 1) / Metrics.squeezed
        lines = [true, false].flatMap { isUpright -> [Line] in
            let gap = Self.gap(map, isUpright, room.scale)
            let range = Self.range(corners, map, isUpright, limit)
            return Self.offsets(range, gap).map { offset in
                let place = Double(offset)
                let ends = isUpright ? (Spot(place, -limit), Spot(place, limit)) : (Spot(-limit, place), Spot(limit, place))
                let thickness = offset == 0 ? Self.thickness(ofAxis: isUpright, map) : Self.thickness(of: offset, gap)
                return Line(isUpright: isUpright, offset: offset, from: ends.0, to: ends.1, thickness: thickness)
            }
        }
    }

    private static func corners(of room: StageRoom) -> [Spot] {
        let box = room.reach
        return [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)].map(room.spot)
    }

    /// How far apart two neighbours of one direction are, in points.
    private static func gap(_ map: LinearMap, _ isUpright: Bool, _ scale: CGSize) -> Double {
        let (first, second) = (Spot(map.a * scale.width, map.c * scale.height), Spot(map.b * scale.width, map.d * scale.height))
        let (across, along) = isUpright ? (first, second) : (second, first)
        guard along.length > 1e-9 else { return across.length }
        return abs(across.x * along.y - across.y * along.x) / along.length
    }

    /// Between which places lines of one direction can be seen: those of the paper, pulled back through the map.
    private static func range(_ corners: [Spot], _ map: LinearMap, _ isUpright: Bool, _ limit: Double) -> ClosedRange<Double> {
        let all = -limit ... limit
        guard map.determinant != 0 else { return all }
        let places = corners.map { isUpright ? (map.d * $0.x - map.b * $0.y) / map.determinant : (map.a * $0.y - map.c * $0.x) / map.determinant }
        guard let low = places.min(), let high = places.max(), low.isFinite, high.isFinite else { return all }
        return min(low, high).clamped(to: all) ... max(low, high).clamped(to: all)
    }

    // MARK: - Which ones

    /// 1, 5, 10, 50, 100 and so on: each of them counts by the one before.
    private static let steps: [Double] = (0 ... 8).flatMap { power in [1, 5].map { $0 * pow(10, Double(power)) } }

    /// Zero is always there, since the axes are what one looks for.
    private static func offsets(_ range: ClosedRange<Double>, _ gap: Double) -> [Int] {
        guard let step = steps.first(where: { $0 * gap > Metrics.close }), step <= Metrics.last else { return range.contains(0) ? [0] : [] }
        let first = (range.lowerBound / step).rounded(.up), last = (range.upperBound / step).rounded(.down)
        guard first <= last else { return [] }
        return stride(from: first, through: last, by: 1).map { Int($0 * step) }
    }

    private static func thickness(of offset: Int, _ gap: Double) -> CGFloat {
        let step = steps.last { Double(offset).truncatingRemainder(dividingBy: $0) == 0 } ?? 1
        return CGFloat(Ease.smooth((step * gap - Metrics.close) / (Metrics.clear - Metrics.close)))
    }

    /// Where both axes come to lie on one line, only the longer one is drawn, or the two hands would make a braid.
    private static func thickness(ofAxis isUpright: Bool, _ map: LinearMap) -> CGFloat {
        let (first, second) = (Spot(map.a, map.c), Spot(map.b, map.d))
        let isShorter = isUpright ? second.length <= first.length : first.length < second.length
        guard isShorter, first.length > 0, second.length > 0 else { return isShorter ? 0 : 1 }
        return CGFloat(Ease.smooth(abs(map.determinant) / (first.length * second.length) / 0.12))
    }

    /// Whether every single step can be seen, so that nobody needs numbers to know what a square is.
    static func showsEveryStep(in room: StageRoom) -> Bool { min(room.scale.width, room.scale.height) >= Metrics.clear }
}

/// Ways from 0 to 1.
enum Ease {
    static func smooth(_ value: Double) -> Double {
        let part = value.clamped(to: 0 ... 1)
        return part * part * (3 - 2 * part)
    }

    /// How far a value is between two others.
    static func ramp(_ value: Double, _ from: Double, _ to: Double) -> Double { smooth((value - from) / (to - from)) }
}

extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double { Swift.min(Swift.max(self, range.lowerBound), range.upperBound) }
}
