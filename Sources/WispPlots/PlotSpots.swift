import CoreGraphics
import WispVisuals

/// Where the names of curves and shapes may stand. The number and the order of the spots never change, because a name keeps the one it got for
/// the whole of a play.
struct PlotSpots {
    private enum Metrics {
        static let samples = 48
        static let halvings = 12
        /// Along the part of a curve that can be seen, from its right end, where it is read last.
        static let parts = [0.94, 0.8, 0.62, 0.42, 0.24, 0.06]
        static let pathSamples = 96
        /// Up and to the right first, on paper, where down is more.
        static let ways = [(1.0, -1.0), (-1, -1), (1, 1), (-1, 1), (1, 0), (0, -1)].map { CGVector(dx: $0, dy: $1) }
    }

    let room: StageRoom

    // MARK: - Curves

    func on(_ graph: Graph) -> [Spot] {
        let span = CurveTracer.visible(graph, in: room)
        guard span.from < span.to else { return [] }
        let (from, to) = longestRun(of: graph, from: span.from, to: span.to) ?? span
        return Metrics.parts.map { spot(graph, from + (to - from) * $0) }
    }

    private func spot(_ graph: Graph, _ x: Double) -> Spot { graph.placement(Spot(x, graph.height(at: x))) }

    private func isShown(_ graph: Graph, _ x: Double) -> Bool { room.area.contains(room.point(spot(graph, x))) }

    /// The longest part of the curve that stays on the paper, with exact ends, so that a name glides along as the curve moves. Of two that are as
    /// long, the right one.
    private func longestRun(of graph: Graph, from: Double, to: Double) -> (from: Double, to: Double)? {
        let places = (0 ... Metrics.samples).map { from + (to - from) * Double($0) / Double(Metrics.samples) }
        let shown = zip(places, graph.heights(at: places)).map { room.area.contains(room.point(graph.placement(Spot($0, $1)))) }
        let runs = places.indices.split { !shown[$0] }
        guard let longest = runs.map(\.count).max(), let run = runs.last(where: { $0.count + 1 >= longest }),
              let first = run.first, let last = run.last else { return nil }
        return (first > 0 ? edge(graph, in: places[first], out: places[first - 1]) : places[first],
                last < places.count - 1 ? edge(graph, in: places[last], out: places[last + 1]) : places[last])
    }

    private func edge(_ graph: Graph, in inside: Double, out outside: Double) -> Double {
        (0 ..< Metrics.halvings).reduce((inside, outside)) { ends, _ in
            let middle = (ends.0 + ends.1) / 2
            return isShown(graph, middle) ? (middle, ends.1) : (ends.0, middle)
        }.0
    }

    // MARK: - Rows of dots

    private static let mostTerms = 1000

    private static func counts(_ from: Double, _ to: Double) -> [Double] {
        let (low, high) = (min(from, to).rounded(.up), max(from, to).rounded(.down))
        guard low <= high else { return [] }
        let counts = Array(stride(from: low, through: min(high, low + Double(mostTerms)), by: 1))
        return from <= to ? counts : counts.reversed()
    }

    /// The dots of a sequence, as far as they are on the paper from left to right.
    static func terms(of graph: Graph, in room: StageRoom) -> [Spot] {
        let counts = counts(max(graph.from ?? room.x.lowerBound, room.x.lowerBound), min(graph.to ?? room.x.upperBound, room.x.upperBound))
        return zip(counts, graph.heights(at: counts)).map { graph.placement(Spot($0, $1)) }.filter(\.isFinite)
    }

    static func terms(of trail: Trail) -> [Spot] { trail.spots(at: counts(trail.from, trail.to)).filter(\.isFinite) }

    static func some(of dots: [Spot]) -> [Spot] {
        dots.isEmpty ? [] : [1, 0.8, 0.6, 0.4, 0.2, 0].map { dots[Int(Double(dots.count - 1) * $0)] }
    }

    // MARK: - Around

    /// The outermost points of an equation, so that its name stands outside of it.
    func around(_ curve: TracedCurve) -> [Spot] {
        let points = curve.pieces.joined().filter(room.area.contains)
        guard let first = points.first else { return [] }
        return Metrics.ways.map { way in room.spot(points.reduce(first) { $1.along(way) > $0.along(way) ? $1 : $0 }) }
    }

    /// The same for a path. Between two samples the outermost point is looked for, or the name would hop from one to the next.
    func around(_ trail: Trail) -> [Spot] {
        func time(_ part: Double) -> Double { trail.from + (trail.to - trail.from) * part / Double(Metrics.pathSamples) }
        let points = trail.spots(at: (0 ... Metrics.pathSamples).map { time(Double($0)) }).map(room.point)
        let shown = points.indices.filter { room.area.contains(points[$0]) }
        guard let first = shown.first else { return [] }
        return Metrics.ways.map { way in
            func reach(_ part: Double) -> CGFloat { room.point(trail.spot(at: time(part))).along(way) }
            let best = shown.reduce(first) { points[$1].along(way) > points[$0].along(way) ? $1 : $0 }
            let ends = (Double(max(best - 1, 0)), Double(min(best + 1, Metrics.pathSamples)))
            let (low, high) = (0 ..< Metrics.halvings).reduce(ends) { ends, _ in
                let third = (ends.1 - ends.0) / 3
                return reach(ends.0 + third) < reach(ends.1 - third) ? (ends.0 + third, ends.1) : (ends.0, ends.1 - third)
            }
            return trail.spot(at: time((low + high) / 2))
        }
    }

    // MARK: - Shapes

    /// In the thick of the area, and for a tall one near its top and its foot.
    func inside(_ top: Graph, _ bottom: Graph?) -> [Spot] {
        let (from, to) = (max(top.from ?? 0, room.x.lowerBound), min(top.to ?? 0, room.x.upperBound))
        guard from <= to else { return [] }
        func cut(_ height: Double) -> Double { max(room.y.lowerBound, min(room.y.upperBound, height)) }
        func strip(_ x: Double) -> (middle: Double, size: Double) {
            let (first, second) = (cut(top.height(at: x)), cut(bottom?.height(at: x) ?? 0))
            return ((first + second) / 2, abs(first - second))
        }
        let places = (0 ... Metrics.samples).map { from + (to - from) * Double($0) / Double(Metrics.samples) }
        let sizes = places.map { strip($0).size }.map { $0.isFinite ? $0 : 0 }
        let whole = sizes.reduce(0, +)
        let center = whole > 0 ? zip(places, sizes).reduce(0) { $0 + $1.0 * $1.1 } / whole : (from + to) / 2
        let thick = strip(center)
        return [center, center + (to - center) * 0.4, center + (from - center) * 0.4].map { Spot($0, strip($0).middle) }
            + [0.36, -0.36].map { Spot(center, thick.middle + thick.size * $0) }
    }

    func on(_ bars: [StageForm.Bar]) -> [Spot] {
        guard !bars.isEmpty else { return [] }
        return [0.5, 0.75, 0.25, 0.95, 0.05].map { bars[Int(Double(bars.count - 1) * $0)] }.map { Spot(($0.from + $0.to) / 2, $0.height) }
    }

    /// The name of a field stands in a corner of the paper.
    var corners: [Spot] {
        [(0.93, 0.96), (0.07, 0.96), (0.93, 0.04), (0.07, 0.04)].map { across, up in
            Spot(room.x.lowerBound + (room.x.upperBound - room.x.lowerBound) * across, room.y.lowerBound + (room.y.upperBound - room.y.lowerBound) * up)
        }
    }
}

private extension CGPoint {
    /// How far it lies in a direction.
    func along(_ way: CGVector) -> CGFloat { x * way.dx + y * way.dy }
}
