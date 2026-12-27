import CoreGraphics

/// Where the pointer was at one moment. `time` is in seconds from any start.
public struct PointerSample: Equatable, Sendable {
    public let place: CGPoint
    public let time: Double

    public init(_ place: CGPoint, at time: Double) {
        self.place = place
        self.time = time
    }
}

/// The way the pointer went, without the steps that are too small to mean anything.
public struct PointerPath: Equatable, Sendable {
    /// A hand that rests on the mouse moves it less than this, in points.
    public static let smallestStep: CGFloat = 3

    public let samples: [PointerSample]

    /// Keeps the first sample and every one that is a step away from the last one kept.
    public init(thinning samples: [PointerSample]) {
        self.samples = samples.reduce(into: []) { kept, sample in
            guard let last = kept.last, last.place.gap(to: sample.place) < Self.smallestStep else { return kept.append(sample) }
        }
    }

    public var points: [CGPoint] { samples.map(\.place) }
}

// MARK: - Shape

/// Measures of a drawn line. All of them are the same whichever way up the y axis points.
extension [CGPoint] {
    /// The box around all points. Null without any.
    var bounds: CGRect {
        guard var (left, low) = first.map({ ($0.x, $0.y) }) else { return .null }
        var (right, high) = (left, low)
        for point in self {
            (left, right) = (Swift.min(left, point.x), Swift.max(right, point.x))
            (low, high) = (Swift.min(low, point.y), Swift.max(high, point.y))
        }
        return CGRect(x: left, y: low, width: right - left, height: high - low)
    }

    var length: CGFloat { zip(self, dropFirst()).reduce(0) { $0 + $1.0.gap(to: $1.1) } }

    /// What the line turns by at each of its corners, in radians. Turns to the left and to the right have opposite signs.
    var turns: [CGFloat] {
        guard count > 2 else { return [] }
        return indices.dropFirst().dropLast().map { CGVector(self[$0 - 1], self[$0]).turn(to: CGVector(self[$0], self[$0 + 1])) }
    }

    /// The area inside the closed line, positive when it runs from the x axis toward the y axis.
    var area: CGFloat {
        guard let last else { return 0 }
        return zip([last] + self, self).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y } / 2
    }

    /// The farthest reach of the closed line from its middle, against the nearest one. It is measured in the oval with the same
    /// spread, so that any oval has 1, flat and tilted ones too.
    var unevenness: CGFloat {
        guard let spread = AreaSpread(corners: self) else { return .infinity }
        let reaches = map(spread.reach)
        guard let nearest = reaches.min(), let farthest = reaches.max(), nearest > 0 else { return .infinity }
        return farthest / nearest
    }

    /// Points at equal distances along the line, with both its ends.
    func resampled(spacing: CGFloat) -> [CGPoint] {
        guard let first, let last, spacing > 0 else { return self }
        var (result, rest) = ([first], spacing)
        for (from, to) in zip(self, dropFirst()) {
            let step = from.gap(to: to)
            var walked = rest
            while walked < step {
                result.append(from.toward(to, by: walked / step))
                walked += spacing
            }
            rest = walked - step
        }
        // A last piece that is much shorter than the others would point anywhere.
        if result.count > 1, result[result.count - 1].gap(to: last) < spacing / 2 { result.removeLast() }
        return result + [last]
    }

    /// Whether a point lies inside the closed line.
    func encloses(_ point: CGPoint) -> Bool {
        guard let last else { return false }
        return zip([last] + self, self).reduce(false) { isInside, side in
            let (a, b) = side
            guard (a.y > point.y) != (b.y > point.y) else { return isInside }
            return point.x < a.x + (point.y - a.y) / (b.y - a.y) * (b.x - a.x) ? !isInside : isInside
        }
    }
}

/// Where the area inside a closed line has its middle, and how far it spreads along both axes.
private struct AreaSpread {
    private let middle: CGPoint
    private let across: CGFloat, up: CGFloat, both: CGFloat

    /// Nil when the line has no area.
    init?(corners: [CGPoint]) {
        guard let origin = corners.first else { return nil }
        // Counted from a corner, because the squares of places far out on a desktop leave no digits for a small loop.
        let sides = zip(corners, corners.dropFirst() + corners.prefix(1)).map { (CGVector(origin, $0), CGVector(origin, $1)) }
        var (area, sumX, sumY, sumXX, sumYY, sumXY) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        for (a, b) in sides {
            let part = a.cross(b)
            area += part / 2
            sumX += (a.dx + b.dx) * part / 6
            sumY += (a.dy + b.dy) * part / 6
            sumXX += (a.dx * a.dx + a.dx * b.dx + b.dx * b.dx) * part / 12
            sumYY += (a.dy * a.dy + a.dy * b.dy + b.dy * b.dy) * part / 12
            sumXY += (a.dx * b.dy + 2 * a.dx * a.dy + 2 * b.dx * b.dy + b.dx * a.dy) * part / 24
        }
        guard abs(area) > 1 else { return nil }
        let (x, y) = (sumX / area, sumY / area)
        middle = CGPoint(x: origin.x + x, y: origin.y + y)
        (across, up, both) = (sumXX / area - x * x, sumYY / area - y * y, sumXY / area - x * y)
        guard across * up - both * both > 0.01 else { return nil }
    }

    func reach(of point: CGPoint) -> CGFloat {
        let way = CGVector(middle, point)
        let square = up * way.dx * way.dx - 2 * both * way.dx * way.dy + across * way.dy * way.dy
        return (square / (across * up - both * both)).squareRoot()
    }
}

extension CGPoint {
    func gap(to other: CGPoint) -> CGFloat { hypot(other.x - x, other.y - y) }

    func toward(_ other: CGPoint, by part: CGFloat) -> CGPoint {
        CGPoint(x: x + (other.x - x) * part, y: y + (other.y - y) * part)
    }
}

extension CGVector {
    init(_ from: CGPoint, _ to: CGPoint) { self.init(dx: to.x - from.x, dy: to.y - from.y) }

    func cross(_ other: CGVector) -> CGFloat { dx * other.dy - dy * other.dx }

    /// The angle to another direction, from minus to plus half a turn.
    func turn(to other: CGVector) -> CGFloat { atan2(cross(other), dx * other.dx + dy * other.dy) }
}
