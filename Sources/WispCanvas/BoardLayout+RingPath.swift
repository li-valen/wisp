import CoreGraphics

/// A line of a ring from the middle of one node to the middle of another, before it is cut at their borders.
enum RingPath {
    case arc(from: CGFloat, to: CGFloat, radii: CGSize)
    case cubic(CGPoint, CGPoint, CGPoint, CGPoint)

    /// How far a chord bends toward the middle of the ring. At 0 it would go all the way.
    private static let chordPull: CGFloat = 0.35
    private static let scanSteps = 64
    private static let refinements = 14

    /// `twist` bends it to the side as well, which parts two lines that run between the same nodes.
    static func chord(from start: CGPoint, to end: CGPoint, twist: CGFloat) -> RingPath {
        let middle = start.moved(toward: end, by: 0.5)
        let control = CGPoint(
            x: middle.x * chordPull - (end.y - start.y) * twist, y: middle.y * chordPull + (end.x - start.x) * twist
        )
        return .cubic(start, start.moved(toward: control, by: 2 / 3), end.moved(toward: control, by: 2 / 3), end)
    }

    static func point(at angle: CGFloat, on radii: CGSize) -> CGPoint {
        CGPoint(x: radii.width * cos(angle), y: radii.height * sin(angle))
    }

    private func point(at part: CGFloat) -> CGPoint {
        switch self {
        case let .arc(from, to, radii): return Self.point(at: from + (to - from) * part, on: radii)
        case let .cubic(start, control1, control2, end):
            return EdgeCurve.Segment(control1: control1, control2: control2, end: end).point(from: start, at: part)
        }
    }

    /// The part between two nodes, from border to border. Nil when they hide its middle.
    func trimmed(between first: LaidOutBoard.Node, and second: LaidOutBoard.Node) -> EdgeCurve? {
        guard let start = border(of: first, toward: 0), let end = border(of: second, toward: 1) else { return nil }
        return curve(from: start, to: end)
    }

    /// Where the line meets the border of a node, looking from its middle toward one end.
    private func border(of node: LaidOutBoard.Node, toward end: CGFloat) -> CGFloat? {
        func isInside(_ part: CGFloat) -> Bool { node.shape.contains(point(at: part), in: node.frame) }
        guard !isInside(0.5) else { return nil }
        let steps = (1 ... Self.scanSteps).lazy.map { 0.5 + (end - 0.5) * CGFloat($0) / CGFloat(Self.scanSteps) }
        guard let hit = steps.first(where: isInside) else { return nil }
        var (outside, inside) = (hit - (end - 0.5) / CGFloat(Self.scanSteps), hit)
        for _ in 0 ..< Self.refinements {
            let middle = (outside + inside) / 2
            if isInside(middle) { inside = middle } else { outside = middle }
        }
        return outside
    }

    private func curve(from start: CGFloat, to end: CGFloat) -> EdgeCurve {
        switch self {
        case let .arc(from, to, radii):
            return Self.arc(from: from + (to - from) * start, to: from + (to - from) * end, radii: radii)
        case let .cubic(a, b, c, d):
            /// The blossom of the curve gives the control points of any part of it.
            func blossom(_ t: CGFloat, _ u: CGFloat, _ v: CGFloat) -> CGPoint {
                let (ab, bc, cd) = (a.moved(toward: b, by: t), b.moved(toward: c, by: t), c.moved(toward: d, by: t))
                return ab.moved(toward: bc, by: u).moved(toward: bc.moved(toward: cd, by: u), by: v)
            }
            return EdgeCurve(start: point(at: start), segments: [
                .init(control1: blossom(start, start, end), control2: blossom(start, end, end), end: point(at: end)),
            ])
        }
    }

    /// Cubics follow an ellipse to within a hair for up to a quarter turn each.
    private static func arc(from start: CGFloat, to end: CGFloat, radii: CGSize) -> EdgeCurve {
        let count = max(1, Int(((end - start) / (.pi / 2)).rounded(.up)))
        let sweep = (end - start) / CGFloat(count)
        let reach = 4 / 3 * tan(sweep / 4)
        let segments = (0 ..< count).map { index -> EdgeCurve.Segment in
            let (a, b) = (start + sweep * CGFloat(index), start + sweep * CGFloat(index + 1))
            let (p, q) = (point(at: a, on: radii), point(at: b, on: radii))
            return .init(
                control1: CGPoint(x: p.x - reach * radii.width * sin(a), y: p.y + reach * radii.height * cos(a)),
                control2: CGPoint(x: q.x + reach * radii.width * sin(b), y: q.y - reach * radii.height * cos(b)), end: q
            )
        }
        return EdgeCurve(start: point(at: start, on: radii), segments: segments)
    }
}

extension CGRect {
    /// Whether a straight line between two points meets the rectangle.
    func isTouched(from a: CGPoint, to b: CGPoint) -> Bool {
        guard max(a.x, b.x) >= minX, min(a.x, b.x) <= maxX, max(a.y, b.y) >= minY, min(a.y, b.y) <= maxY else { return false }
        func side(_ x: CGFloat, _ y: CGFloat) -> CGFloat { (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x) }
        let sides = (side(minX, minY), side(maxX, minY), side(minX, maxY), side(maxX, maxY))
        let isAllAfter = sides.0 > 0 && sides.1 > 0 && sides.2 > 0 && sides.3 > 0
        let isAllBefore = sides.0 < 0 && sides.1 < 0 && sides.2 < 0 && sides.3 < 0
        return !isAllAfter && !isAllBefore
    }
}
