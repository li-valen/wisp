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

    /// How far the line turns in all, in radians. Turns to the left and to the right cancel each other out.
    var turning: CGFloat {
        guard count > 2 else { return 0 }
        return indices.dropFirst().dropLast().reduce(0) { sum, index in
            sum + CGVector(self[index - 1], self[index]).turn(to: CGVector(self[index], self[index + 1]))
        }
    }

    /// The area inside the closed line, positive when it runs from the x axis toward the y axis.
    var area: CGFloat {
        guard let last else { return 0 }
        return zip([last] + self, self).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y } / 2
    }

    /// The corners of a rubber band around all points.
    var hull: [CGPoint] {
        let sorted = sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        guard sorted.count > 2 else { return sorted }
        func half(_ points: some Sequence<CGPoint>) -> ArraySlice<CGPoint> {
            points.reduce(into: [CGPoint]()) { chain, point in
                while chain.count > 1, CGVector(chain[chain.count - 2], chain[chain.count - 1]).cross(CGVector(chain[chain.count - 1], point)) <= 0 {
                    chain.removeLast()
                }
                chain.append(point)
            }.dropLast()
        }
        return Array(half(sorted) + half(sorted.reversed()))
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
