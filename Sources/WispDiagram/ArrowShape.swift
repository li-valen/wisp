import CoreGraphics

/// The strokes and heads of an arrow, drawn as far as `tip`.
struct ArrowShape: Equatable {
    struct Head: Equatable {
        let tip: CGPoint
        /// The middle of the flat end.
        let back: CGPoint
    }

    let strokes: [[CGPoint]]
    let width: CGFloat
    let heads: [Head]
    /// The two barbs of a mono: an end, the point where they meet, and the other end. Else empty.
    let tail: [CGPoint]

    var isEmpty: Bool { strokes.isEmpty && heads.isEmpty }

    /// `tip` runs from 0 to 1. `openness` tells how far each gap has opened, from 0 to 1.
    init(_ arrow: LaidOutDiagram.Arrow, scale: CGFloat, tip part: CGFloat, openness: (LaidOutDiagram.Cut) -> CGFloat = { _ in 1 }) {
        let (route, kind) = (arrow.route, arrow.kind)
        let tip = route.length * part
        width = kind == .equal ? max(DiagramMetrics.thinnestLine, DiagramMetrics.equalLine * scale) : Self.lineWidth(scale)
        guard tip > 0.01 else {
            (strokes, heads, tail) = ([], [], [])
            return
        }
        // While the arrow is still short, its head is small.
        let headRoom = DiagramMetrics.headsLength(kind) * scale
        let zoom = headRoom > 0 ? min(1, tip * 0.7 / headRoom) : 1
        heads = (0 ..< Self.headCount(kind)).map { index in
            let front = tip - CGFloat(index) * DiagramMetrics.secondHead * scale * zoom
            return Head(tip: route.point(at: front), back: route.point(at: front - DiagramMetrics.headLength * scale * zoom))
        }
        let start = kind == .mono ? DiagramMetrics.tailLength * scale : 0
        let end = heads.isEmpty ? tip : tip - (headRoom - DiagramMetrics.headOverlap * scale) * zoom
        tail = kind == .mono && tip > start ? Self.barbs(of: route, scale: scale) : []
        let gaps = arrow.cuts.map { cut in (cut.at * route.length, cut.reach * openness(cut)) }.filter { $0.1 > 0 }
        let whole = kind == .dashed ? Self.dashes(length: route.length - headRoom + scale, scale: scale) : [(start, route.length)]
        // A gap may leave a crumb of a dash, which is better left out.
        let crumb = gaps.isEmpty ? 0 : min(DiagramMetrics.crumb * scale, tip / 2)
        let ranges = gaps.reduce(whole.map { ($0.0, min($0.1, end)) }) { ranges, gap in
            ranges.flatMap { [($0.0, min($0.1, gap.0 - gap.1)), (max($0.0, gap.0 + gap.1), $0.1)] }.filter { $0.1 - $0.0 > crumb }
        }
        let lines = ranges.map { route.points(from: $0.0, to: $0.1) }.filter { $0.count > 1 }
        let offset = DiagramMetrics.equalOffset * scale
        strokes = kind == .equal ? lines.flatMap { [$0.shiftedLeft(by: offset), $0.shiftedLeft(by: -offset)] } : lines
    }

    static func lineWidth(_ scale: CGFloat) -> CGFloat { max(DiagramMetrics.thinnestLine, DiagramMetrics.line * scale) }

    private static func headCount(_ kind: MapKind) -> Int { kind == .equal ? 0 : kind == .epi ? 2 : 1 }

    /// Whole dashes only, so the line starts and ends with one. Dashes and gaps stretch a little to make that work.
    private static func dashes(length: CGFloat, scale: CGFloat) -> [(CGFloat, CGFloat)] {
        let (dash, gap) = (DiagramMetrics.dash * scale, DiagramMetrics.dashGap * scale)
        let count = max(2, ((length + gap) / (dash + gap)).rounded())
        let stretch = length / (count * dash + (count - 1) * gap)
        return (0 ..< Int(count)).map { index in
            let start = CGFloat(index) * (dash + gap) * stretch
            return (start, start + dash * stretch)
        }
    }

    private static func barbs(of route: DiagramRoute, scale: CGFloat) -> [CGPoint] {
        let (start, along) = (route.point(at: 0), route.direction(at: 0))
        let out = along.turnedLeft * (DiagramMetrics.tailHalfWidth * scale)
        return [start + out, start + along * (DiagramMetrics.tailLength * scale), start - out]
    }
}

extension LaidOutDiagram.Cut {
    /// The gap is there once the arrow above has reached it, and not before.
    func openness(overTip: CGFloat, overLength: CGFloat, scale: CGFloat) -> CGFloat {
        guard overTip > 0 else { return 0 }
        let lead = 2 * DiagramMetrics.crossingGap * scale
        return DiagramEase.clamp(((overTip - overAt) * overLength + lead) / lead)
    }
}
