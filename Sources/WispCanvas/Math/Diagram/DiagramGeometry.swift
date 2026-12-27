import CoreGraphics

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }

    var norm: CGFloat { hypot(x, y) }
    /// The same direction with length 1, or to the right when there is no direction.
    var unit: CGPoint { norm > 1e-9 ? self * (1 / norm) : CGPoint(x: 1, y: 0) }
    /// A quarter turn to the left of someone who walks in this direction. On screen, left of "right" is up.
    var turnedLeft: CGPoint { CGPoint(x: y, y: -x) }

    func dot(_ other: CGPoint) -> CGFloat { x * other.x + y * other.y }
    func cross(_ other: CGPoint) -> CGFloat { x * other.y - y * other.x }
    func turned(by angle: CGFloat) -> CGPoint { CGPoint(x: x * cos(angle) - y * sin(angle), y: x * sin(angle) + y * cos(angle)) }
    func blended(to other: CGPoint, _ part: CGFloat) -> CGPoint { self + (other - self) * part }

    /// The distance to the straight line between two points.
    func distance(fromSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let along = b - a
        let part = max(0, min(1, (self - a).dot(along) / max(along.dot(along), 1e-9)))
        return (a + along * part - self).norm
    }
}

extension CGRect {
    init(middle: CGPoint, size: CGSize) {
        self.init(x: middle.x - size.width / 2, y: middle.y - size.height / 2, width: size.width, height: size.height)
    }

    var corners: [CGPoint] {
        [CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY), CGPoint(x: maxX, y: maxY), CGPoint(x: minX, y: maxY)]
    }

    func separation(from point: CGPoint) -> CGFloat {
        hypot(max(minX - point.x, 0, point.x - maxX), max(minY - point.y, 0, point.y - maxY))
    }

    func separation(from other: CGRect) -> CGFloat {
        hypot(max(other.minX - maxX, 0, minX - other.maxX), max(other.minY - maxY, 0, minY - other.maxY))
    }

    /// Zero where the straight line between two points meets the rectangle.
    func separation(fromSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let ends = min(separation(from: a), separation(from: b))
        guard ends > 0, !isCrossed(by: a, b) else { return 0 }
        return corners.reduce(ends) { min($0, $1.distance(fromSegment: a, b)) }
    }

    private func isCrossed(by a: CGPoint, _ b: CGPoint) -> Bool {
        guard max(a.x, b.x) >= minX, min(a.x, b.x) <= maxX, max(a.y, b.y) >= minY, min(a.y, b.y) <= maxY else { return false }
        let sides = corners.map { (b - a).cross($0 - a) }
        return sides.contains { $0 >= 0 } && sides.contains { $0 <= 0 }
    }

    func blended(to other: CGRect, _ part: CGFloat) -> CGRect {
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * part }
        return CGRect(
            x: mix(minX, other.minX), y: mix(minY, other.minY), width: mix(width, other.width), height: mix(height, other.height)
        )
    }
}

extension Array where Element == CGPoint {
    /// Twice counted corners are fine. Positive when the corners run clockwise on screen.
    var signedArea: CGFloat {
        zip(self, dropFirst() + prefix(1)).reduce(0) { $0 + $1.0.cross($1.1) } / 2
    }

    var bounds: CGRect {
        guard let first else { return .null }
        let (low, high) = reduce((first, first)) { box, point in
            (CGPoint(x: Swift.min(box.0.x, point.x), y: Swift.min(box.0.y, point.y)),
             CGPoint(x: Swift.max(box.1.x, point.x), y: Swift.max(box.1.y, point.y)))
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }

    /// The part of the polygon that is at least `distance` inside the line through each of its sides. Always convex.
    func inset(by distance: CGFloat) -> [CGPoint] {
        let turn: CGFloat = signedArea > 0 ? -1 : 1
        let inner = zip(self, dropFirst() + prefix(1)).filter { ($0.1 - $0.0).norm > 0.01 }.reduce(self) { polygon, side in
            let inward = (side.1 - side.0).unit.turnedLeft * turn
            func depth(_ point: CGPoint) -> CGFloat { (point - side.0).dot(inward) - distance }
            return zip(polygon, polygon.dropFirst() + polygon.prefix(1)).flatMap { a, b -> [CGPoint] in
                let (from, to) = (depth(a), depth(b))
                let kept = from >= 0 ? [a] : []
                return (from >= 0) == (to >= 0) ? kept : kept + [a.blended(to: b, from / (from - to))]
            }
        }
        return inner.withoutRepeats.corners
    }

    private var withoutRepeats: [CGPoint] {
        indices.filter { (self[$0] - self[($0 + 1) % count]).norm > 0.1 }.map { self[$0] }
    }

    /// The points at which the outline turns.
    private var corners: [CGPoint] {
        indices.filter { index in
            let (before, after) = (self[(index + count - 1) % count], self[(index + 1) % count])
            return abs((self[index] - before).unit.cross((after - self[index]).unit)) > 0.001
        }.map { self[$0] }
    }

    /// Whether a point is inside the polygon with these corners.
    func encloses(_ point: CGPoint) -> Bool {
        zip(self, dropFirst() + prefix(1)).reduce(false) { isInside, side in
            let (a, b) = side
            guard (a.y > point.y) != (b.y > point.y) else { return isInside }
            return point.x < a.x + (point.y - a.y) / (b.y - a.y) * (b.x - a.x) ? !isInside : isInside
        }
    }
}

/// A line with rounded ends, or a round spot: something that labels must keep away from.
struct DiagramObstacle {
    let points: [CGPoint]
    let radius: CGFloat
    let bounds: CGRect

    init(_ points: [CGPoint], radius: CGFloat) {
        self.points = points
        self.radius = radius
        bounds = points.bounds.insetBy(dx: -radius, dy: -radius)
    }

    /// How far the edge of the line is from `box`, or any number above `limit` when it is further than that.
    func separation(from box: CGRect, limit: CGFloat) -> CGFloat {
        guard bounds.separation(from: box) <= limit else { return limit + 1 }
        guard points.count > 1 else { return points.first.map { box.separation(from: $0) - radius } ?? limit + 1 }
        return zip(points, points.dropFirst()).reduce(limit + 1 + radius) { min($0, box.separation(fromSegment: $1.0, $1.1)) } - radius
    }

    /// Whether the edges of two lines are closer than `limit`, judged by the points of each.
    func comesClose(to other: DiagramObstacle, limit: CGFloat) -> Bool {
        guard bounds.separation(from: other.bounds) < limit else { return false }
        return points.contains { other.separation(from: $0) - radius < limit } || other.points.contains { separation(from: $0) - other.radius < limit }
    }

    func separation(from point: CGPoint) -> CGFloat {
        guard points.count > 1 else { return (points.first.map { ($0 - point).norm } ?? .infinity) - radius }
        return zip(points, points.dropFirst()).reduce(.infinity) { min($0, point.distance(fromSegment: $1.0, $1.1)) } - radius
    }
}
