import CoreGraphics
import WispCanvas
import WispVisuals

/// A curve on the paper, in pieces. It breaks where it has no value and where it jumps.
struct TracedCurve {
    /// Some points are outside of the paper, so whoever draws them has to cut.
    var pieces: [[CGPoint]] = []
    /// Ends that do not belong to the curve, and single points that are missing.
    var rings: [CGPoint] = []
    /// Ends that do, across from a ring.
    var stops: [CGPoint] = []

    /// Whether it ends where it began.
    var isClosed: Bool {
        guard pieces.count == 1, pieces[0].count > 2, let last = pieces[0].last else { return false }
        return pieces[0][0].distance(to: last) < 0.01
    }
}

/// Follows a curve over its running number, closely where it bends and widely where it does not.
///
/// It only asks for places, so graphs and paths are the same to it, moved ones too. The samples lie at round numbers, because that is where people's
/// formulas have their holes and jumps.
struct CurveTracer {
    struct Sample {
        let at: Double
        let place: CGPoint

        var isReal: Bool { place.x.isFinite && place.y.isFinite }
    }

    enum Fine {
        /// Points between two samples of a graph at the start.
        static let spacing = 3.0
        /// How far the curve may be from the straight line between two samples.
        static let error: CGFloat = 0.12
        /// Samples further apart than this are looked at again.
        static let longest: CGFloat = 12
        static let rounds = 6
        static let pathSamples = 240
    }

    static let mostSamples = 1400

    /// Many at once, because that is faster than one after the other.
    let places: ([Double]) -> [CGPoint]
    /// What can be seen.
    let box: CGRect
    /// How much of the running number is one point on the paper. Nil for a path, which has no holes that anybody asks about.
    let unit: Double?

    func trace(_ start: [Double]) -> TracedCurve {
        var samples = zip(start, places(start)).map(Sample.init)
        for _ in 0 ..< Fine.rounds {
            let coarse = coarse(samples)
            guard !coarse.isEmpty, samples.count + coarse.count <= Self.mostSamples else { break }
            samples = split(samples, at: coarse)
        }
        return joined(samples)
    }

    func sample(_ at: Double) -> Sample { Sample(at: at, place: places([at])[0]) }

    // MARK: - Closer where it bends

    /// Whether the straight way between two places can be seen.
    func isSeen(_ from: CGPoint, _ to: CGPoint) -> Bool {
        max(from.x, to.x) >= box.minX && min(from.x, to.x) <= box.maxX && max(from.y, to.y) >= box.minY && min(from.y, to.y) <= box.maxY
    }

    /// The first sample of every pair that needs another one in between.
    private func coarse(_ samples: [Sample]) -> [Int] {
        guard samples.count > 1 else { return [] }
        var isCoarse = Array(repeating: false, count: samples.count - 1)
        for index in isCoarse.indices {
            let (from, to) = (samples[index], samples[index + 1])
            guard from.isReal, to.isReal, isSeen(from.place, to.place) else { continue }
            if from.place.distance(to: to.place) > Fine.longest { isCoarse[index] = true }
            guard index > 0, samples[index - 1].isReal, from.place.distance(fromLine: samples[index - 1].place, to.place) > Fine.error else { continue }
            (isCoarse[index - 1], isCoarse[index]) = (true, true)
        }
        return isCoarse.indices.filter { isCoarse[$0] }
    }

    private func split(_ samples: [Sample], at coarse: [Int]) -> [Sample] {
        let middles = coarse.map { (samples[$0].at + samples[$0 + 1].at) / 2 }
        let found = zip(middles, places(middles)).map(Sample.init)
        var (result, next) = ([Sample](), 0)
        result.reserveCapacity(samples.count + coarse.count)
        for index in samples.indices {
            result.append(samples[index])
            guard next < coarse.count, coarse[next] == index else { continue }
            result.append(found[next])
            next += 1
        }
        return result
    }
}

// MARK: - Graphs and paths

extension CurveTracer {
    static func traced(_ graph: Graph, in room: StageRoom) -> TracedCurve {
        let span = visible(graph, in: room)
        guard span.from < span.to else { return TracedCurve() }
        let tracer = CurveTracer(places: { across in
            zip(across, graph.heights(at: across)).map { room.point(graph.placement(Spot($0, $1))) }
        }, box: room.reach, unit: 1 / room.scale.width)
        return tracer.trace(evenly(from: span.from, to: span.to, spacing: max(Fine.spacing / room.scale.width, (span.to - span.from) / Double(mostSamples / 2))))
    }

    static func traced(_ trail: Trail, in room: StageRoom) -> TracedCurve {
        let (from, way) = (trail.from, trail.to - trail.from)
        let tracer = CurveTracer(places: { parts in
            trail.spots(at: parts.map { from + way * $0 }).map(room.point)
        }, box: room.reach, unit: nil)
        return tracer.trace((0 ... Fine.pathSamples).map { Double($0) / Double(Fine.pathSamples) })
    }

    /// The part of a graph that can be on the paper.
    static func visible(_ graph: Graph, in room: StageRoom) -> (from: Double, to: Double) {
        // One that was turned or sheared can show parts from elsewhere.
        let whole = graph.placement == .still ? room.x : widest(graph.placement, in: room)
        return (max(graph.from ?? -.infinity, whole.lowerBound), min(graph.to ?? .infinity, whole.upperBound))
    }

    /// Everything that the placement brings onto the paper. All that is on it when the map flattens the plane.
    private static func widest(_ placement: Placement, in room: StageRoom) -> ClosedRange<Double> {
        let map = placement.map, determinant = map.determinant
        guard abs(determinant) > 1e-3 else { return room.x }
        let corners = [room.x.lowerBound, room.x.upperBound].flatMap { x in [room.y.lowerBound, room.y.upperBound].map { Spot(x, $0) - placement.shift } }
        let across = corners.map { (map.d * $0.x - map.b * $0.y) / determinant }
        return (across.min() ?? room.x.lowerBound) ... (across.max() ?? room.x.upperBound)
    }

    /// Samples at round numbers no further apart than `spacing`, and the two ends.
    static func evenly(from: Double, to: Double, spacing: Double) -> [Double] {
        let power = Int(log10(spacing).rounded(.down)), unit = pow(10, Double(abs(power)))
        let digit = [5.0, 2, 1].first { (power < 0 ? $0 / unit : $0 * unit) <= spacing } ?? 1
        // As a division, so that a tenth is the number that people write.
        func round(_ count: Double) -> Double { power < 0 ? count * digit / unit : count * digit * unit }
        let (first, last) = ((from / round(1)).rounded(.up), (to / round(1)).rounded(.down))
        guard last >= first else { return [from, to] }
        let slack = round(1) * 1e-6
        return [from] + stride(from: first, through: last, by: 1).map(round).filter { $0 > from + slack && $0 < to - slack } + [to]
    }
}

extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat { hypot(other.x - x, other.y - y) }

    /// How far it is from the straight line through two others.
    func distance(fromLine start: CGPoint, _ end: CGPoint) -> CGFloat {
        let (dx, dy) = (end.x - start.x, end.y - start.y)
        let length = hypot(dx, dy)
        guard length > 1e-9 else { return distance(to: start) }
        return abs(dx * (y - start.y) - dy * (x - start.x)) / length
    }
}
