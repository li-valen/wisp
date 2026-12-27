import CoreGraphics

/// A line on a board, as cubic curves joined end to end.
public struct EdgeCurve: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        public let control1: CGPoint
        public let control2: CGPoint
        public let end: CGPoint
    }

    public let start: CGPoint
    public let segments: [Segment]

    public var end: CGPoint { segments.last?.end ?? start }

    /// The unit vector the line is travelling along when it reaches `end`, for its arrowhead.
    public var endDirection: CGVector {
        guard let last = segments.last else { return CGVector(dx: 1, dy: 0) }
        let origin = segments.count > 1 ? segments[segments.count - 2].end : start
        let from = [last.control2, last.control1, origin].first { $0.distance(to: end) > 0.01 } ?? origin
        let length = max(from.distance(to: end), 0.0001)
        return CGVector(dx: (end.x - from.x) / length, dy: (end.y - from.y) / length)
    }

    public var path: CGPath {
        let path = CGMutablePath()
        path.move(to: start)
        for segment in segments { path.addCurve(to: segment.end, control1: segment.control1, control2: segment.control2) }
        return path
    }

    /// Points along the line, from its start to its end.
    public func points(perSegment count: Int = 12) -> [CGPoint] {
        zip(origins, segments).reduce(into: [start]) { points, piece in
            for step in 1 ... max(count, 1) {
                points.append(piece.1.point(from: piece.0, at: CGFloat(step) / CGFloat(max(count, 1))))
            }
        }
    }
}

extension EdgeCurve.Segment {
    static func line(from start: CGPoint, to end: CGPoint) -> Self {
        Self(control1: start.moved(toward: end, by: 1 / 3), control2: start.moved(toward: end, by: 2 / 3), end: end)
    }

    func point(from start: CGPoint, at t: CGFloat) -> CGPoint {
        let u = 1 - t
        let (a, b, c, d) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
        return CGPoint(
            x: a * start.x + b * control1.x + c * control2.x + d * end.x,
            y: a * start.y + b * control1.y + c * control2.y + d * end.y
        )
    }
}

extension EdgeCurve {
    /// Where each segment starts.
    var origins: [CGPoint] { [start] + segments.dropLast().map(\.end) }

    var reversed: EdgeCurve {
        let pieces = zip(origins, segments).reversed().map { origin, segment in
            Segment(control1: segment.control2, control2: segment.control1, end: origin)
        }
        return EdgeCurve(start: end, segments: Array(pieces))
    }

    /// The exact box around the line, which is tighter than the box around its control points.
    var bounds: CGRect {
        zip(origins, segments).reduce(CGRect(origin: start, size: .zero)) { box, piece in
            let (origin, segment) = piece
            let turns = Self.turns(origin.x, segment.control1.x, segment.control2.x, segment.end.x)
                + Self.turns(origin.y, segment.control1.y, segment.control2.y, segment.end.y)
            return (turns.map { segment.point(from: origin, at: $0) } + [segment.end]).reduce(box) { $0.including($1) }
        }
    }

    /// Where one coordinate of a cubic turns around, strictly between its ends.
    private static func turns(_ p0: CGFloat, _ p1: CGFloat, _ p2: CGFloat, _ p3: CGFloat) -> [CGFloat] {
        let (a, b, c) = (p3 - 3 * p2 + 3 * p1 - p0, 2 * (p2 - 2 * p1 + p0), p1 - p0)
        guard abs(a) > 1e-9 else { return abs(b) > 1e-9 ? [-c / b].filter { $0 > 0 && $0 < 1 } : [] }
        let root = b * b - 4 * a * c
        guard root >= 0 else { return [] }
        return [(-b + root.squareRoot()) / (2 * a), (-b - root.squareRoot()) / (2 * a)].filter { $0 > 0 && $0 < 1 }
    }
}

extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat { hypot(other.x - x, other.y - y) }

    func moved(toward other: CGPoint, by part: CGFloat) -> CGPoint {
        CGPoint(x: x + (other.x - x) * part, y: y + (other.y - y) * part)
    }
}

extension CGRect {
    init(center: CGPoint, size: CGSize) {
        self.init(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }

    var center: CGPoint { CGPoint(x: midX, y: midY) }

    func including(_ point: CGPoint) -> CGRect {
        let (left, top) = (min(minX, point.x), min(minY, point.y))
        return CGRect(x: left, y: top, width: max(maxX, point.x) - left, height: max(maxY, point.y) - top)
    }
}
