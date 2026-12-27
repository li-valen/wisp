import CoreGraphics

/// A line of a ring from the middle of one node to the middle of another, before it is cut at their borders.
struct RingPath {
    /// How far a chord bends toward the middle of the ring. At 0 it would go all the way.
    private static let chordPull: CGFloat = 0.35
    /// How much of the ring's own curve a line between neighbors keeps. A line that follows the ring all the way meets
    /// wide nodes at such a flat angle that its arrowhead lies along their border.
    private static let bulge: CGFloat = 0.52
    private static let scanSteps = 64
    private static let refinements = 14

    private let cubic: (CGPoint, CGPoint, CGPoint, CGPoint)

    /// Between two neighbors, bent the way the ring runs.
    static func bow(from start: CGFloat, to end: CGFloat, radii: CGSize) -> RingPath {
        let (a, b, reach) = (point(at: start, on: radii), point(at: end, on: radii), 4 / 3 * tan((end - start) / 4))
        let first = CGPoint(x: a.x - reach * radii.width * sin(start), y: a.y + reach * radii.height * cos(start))
        let second = CGPoint(x: b.x + reach * radii.width * sin(end), y: b.y - reach * radii.height * cos(end))
        return RingPath(cubic: (
            a, a.moved(toward: b, by: 1 / 3).moved(toward: first, by: bulge), a.moved(toward: b, by: 2 / 3).moved(toward: second, by: bulge), b
        ))
    }

    /// `twist` bends it to the side as well, which parts two lines that run between the same nodes.
    static func chord(from start: CGPoint, to end: CGPoint, twist: CGFloat) -> RingPath {
        let middle = start.moved(toward: end, by: 0.5)
        let control = CGPoint(
            x: middle.x * chordPull - (end.y - start.y) * twist, y: middle.y * chordPull + (end.x - start.x) * twist
        )
        return RingPath(cubic: (start, start.moved(toward: control, by: 2 / 3), end.moved(toward: control, by: 2 / 3), end))
    }

    static func point(at angle: CGFloat, on radii: CGSize) -> CGPoint {
        CGPoint(x: radii.width * cos(angle), y: radii.height * sin(angle))
    }

    private func point(at part: CGFloat) -> CGPoint {
        EdgeCurve.Segment(control1: cubic.1, control2: cubic.2, end: cubic.3).point(from: cubic.0, at: part)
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
        let (a, b, c, d) = cubic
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
