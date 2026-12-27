import CoreGraphics

/// The center line of an arrow, from its tail to its tip, as straight pieces so short that they look curved.
public struct DiagramRoute: Equatable, Sendable {
    public let points: [CGPoint]
    /// How far along the line each point is.
    private let marks: [CGFloat]

    public var length: CGFloat { marks.last ?? 0 }

    public init(_ points: [CGPoint]) {
        self.points = points
        marks = zip(points, points.dropFirst()).reduce(into: points.isEmpty ? [] : [0]) { marks, piece in
            marks.append((marks.last ?? 0) + (piece.1 - piece.0).norm)
        }
    }

    /// A curve that leaves the straight line between its ends by `rise` to the left at its middle.
    init(from start: CGPoint, to end: CGPoint, rise: CGFloat) {
        guard rise != 0 else {
            self.init([start, end])
            return
        }
        let (along, out) = ((end - start) * 0.3, (end - start).unit.turnedLeft * (rise / 0.75))
        self.init(cubic: start, start + along + out, end - along + out, end, pieces: 32)
    }

    init(cubic a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, pieces: Int) {
        self.init((0 ... pieces).map { step in
            let t = CGFloat(step) / CGFloat(pieces)
            let u = 1 - t
            return a * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + d * (t * t * t)
        })
    }

    /// Straight legs with round corners.
    init(corners: [CGPoint], radius: CGFloat) {
        // Two turns share the leg between them. The first and the last leg have only one.
        func room(_ leg: Int) -> CGFloat {
            (corners[leg + 1] - corners[leg]).norm * (leg == 0 || leg == corners.count - 2 ? 0.9 : 0.5)
        }
        let turns = corners.indices.dropFirst().dropLast().flatMap { index -> [CGPoint] in
            let (before, corner, after) = (corners[index - 1], corners[index], corners[index + 1])
            let room = min(radius, room(index - 1), room(index))
            let (a, b) = (corner + (before - corner).unit * room, corner + (after - corner).unit * room)
            let (toA, toB) = (a.blended(to: corner, 0.5523), b.blended(to: corner, 0.5523))
            return DiagramRoute(cubic: a, toA, toB, b, pieces: 10).points
        }
        self.init(corners.prefix(1) + turns + corners.dropFirst().suffix(1))
    }

    public func point(at distance: CGFloat) -> CGPoint {
        guard let first = points.first, let last = points.last, length > 0 else { return points.first ?? .zero }
        guard distance > 0 else { return first }
        guard distance < length else { return last }
        let next = index(after: distance)
        let part = (distance - marks[next - 1]) / max(marks[next] - marks[next - 1], 1e-9)
        return points[next - 1].blended(to: points[next], part)
    }

    /// The direction of travel, with length 1.
    public func direction(at distance: CGFloat) -> CGPoint {
        guard points.count > 1 else { return CGPoint(x: 1, y: 0) }
        let next = index(after: max(0, min(length, distance)))
        return (points[next] - points[next - 1]).unit
    }

    /// The part of the line between two distances from its start. Empty when there is nothing between them.
    public func points(from start: CGFloat, to end: CGFloat) -> [CGPoint] {
        let (start, end) = (max(0, start), min(length, end))
        guard end - start > 0.01 else { return [] }
        let inner = zip(points, marks).filter { $0.1 > start + 0.001 && $0.1 < end - 0.001 }.map(\.0)
        return [point(at: start)] + inner + [point(at: end)]
    }

    func trimmed(from start: CGFloat, to end: CGFloat) -> DiagramRoute { DiagramRoute(points(from: start, to: end)) }

    func mapped(_ change: (CGPoint) -> CGPoint) -> DiagramRoute { DiagramRoute(points.map(change)) }

    /// Moves from this route to `other`, which may have more or fewer points.
    func blended(to other: DiagramRoute, _ part: CGFloat) -> DiagramRoute {
        guard points.count != other.points.count else {
            return DiagramRoute(zip(points, other.points).map { $0.blended(to: $1, part) })
        }
        let count = max(points.count, other.points.count, 2) - 1
        return DiagramRoute((0 ... count).map { step in
            let along = CGFloat(step) / CGFloat(count)
            return point(at: along * length).blended(to: other.point(at: along * other.length), part)
        })
    }

    /// The first point that is after `distance`, at least the second one.
    private func index(after distance: CGFloat) -> Int {
        var (low, high) = (1, marks.count - 1)
        while low < high {
            let middle = (low + high) / 2
            if marks[middle] < distance { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

/// Points beside a line, always the same distance to its left. A negative distance is to the right.
extension Array where Element == CGPoint {
    func shiftedLeft(by distance: CGFloat) -> [CGPoint] {
        guard count > 1 else { return self }
        return indices.map { index in
            let (before, after) = (self[Swift.max(index - 1, 0)], self[Swift.min(index + 1, count - 1)])
            return self[index] + (after - before).unit.turnedLeft * distance
        }
    }
}
