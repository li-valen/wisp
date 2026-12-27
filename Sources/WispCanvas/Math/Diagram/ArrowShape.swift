import CoreGraphics

/// The lines and heads of an arrow, before the pen draws them.
struct ArrowShape: Equatable {
    struct Head: Equatable {
        let tip: CGPoint
        /// Where the head ends on the line.
        let back: CGPoint
    }

    struct Line: Equatable {
        let points: [CGPoint]
        /// Which part of the arrow it is, from 0 at the tail to 1 at the tip.
        let window: ClosedRange<CGFloat>
    }

    let lines: [Line]
    let heads: [Head]
    /// The two barbs of a mono: an end, the point where they meet, and the other end. Else empty.
    let tail: [CGPoint]

    /// `seed` makes the dashes of a dashed arrow a little uneven, always in the same way. Without one they are all alike.
    init(_ arrow: LaidOutDiagram.Arrow, along route: DiagramRoute? = nil, scale: CGFloat, seed: UInt64? = nil) {
        let (route, kind) = (route ?? arrow.route, arrow.kind)
        guard route.length > 0.01 else {
            (lines, heads, tail) = ([], [], [])
            return
        }
        heads = (0 ..< Self.headCount(kind)).map { index in
            let front = route.length - CGFloat(index) * DiagramMetrics.secondHead * scale
            return Head(tip: route.point(at: front), back: route.point(at: front - DiagramMetrics.headLength * scale))
        }
        tail = kind == .mono ? Self.barbs(of: route, scale: scale) : []
        let start = kind == .mono ? DiagramMetrics.tailLength * scale : 0
        let whole = kind == .dashed ? Self.dashes(length: route.length, scale: scale, seed: seed) : [(start, route.length)]
        // A gap may leave a crumb of a dash, which is better left out.
        let crumb = arrow.cuts.isEmpty ? 0 : DiagramMetrics.crumb * scale
        let ranges = arrow.cuts.reduce(whole) { ranges, cut in
            let (at, reach) = (cut.at * route.length, cut.reach)
            return ranges.flatMap { [($0.0, min($0.1, at - reach)), (max($0.0, at + reach), $0.1)] }.filter { $0.1 - $0.0 > crumb }
        }
        let offset = DiagramMetrics.equalOffset * scale
        lines = ranges.sorted { $0.0 < $1.0 }.flatMap { range -> [Line] in
            let points = route.points(from: range.0, to: range.1)
            guard points.count > 1 else { return [] }
            let window = range.0 / route.length ... range.1 / route.length
            let sides = kind == .equal ? [points.shiftedLeft(by: offset), points.shiftedLeft(by: -offset)] : [points]
            return sides.map { Line(points: $0, window: window) }
        }
    }

    private static func headCount(_ kind: MapKind) -> Int { kind == .equal ? 0 : kind == .epi ? 2 : 1 }

    /// Whole dashes only, so the line starts and ends with one. Dashes and gaps stretch a little to make that work.
    private static func dashes(length: CGFloat, scale: CGFloat, seed: UInt64?) -> [(CGFloat, CGFloat)] {
        let (dash, gap) = (DiagramMetrics.dash * scale, DiagramMetrics.dashGap * scale)
        let count = max(2, Int(((length + gap) / (dash + gap)).rounded()))
        /// A dash, a gap, a dash and so on, each a little longer or shorter than it should be.
        let steps = (0 ..< count * 2 - 1).map { index -> CGFloat in
            let play = seed.map { seed in 1 + DiagramMetrics.dashPlay * (CGFloat((seed >> 7 &+ UInt64(index)) &* 0x9E37_79B9_7F4A_7C15 >> 48) / 32_768 - 1) }
            return (index.isMultiple(of: 2) ? dash : gap) * (play ?? 1)
        }
        let stretch = length / steps.reduce(0, +)
        let marks = steps.reduce(into: [CGFloat(0)]) { $0.append($0[$0.count - 1] + $1 * stretch) }
        return (0 ..< count).map { (marks[$0 * 2], marks[$0 * 2 + 1]) }
    }

    private static func barbs(of route: DiagramRoute, scale: CGFloat) -> [CGPoint] {
        let (start, along) = (route.point(at: 0), route.direction(at: 0))
        let out = along.turnedLeft * (DiagramMetrics.tailHalfWidth * scale)
        return [start + out, start + along * (DiagramMetrics.tailLength * scale), start - out]
    }
}
