import CoreGraphics

extension EdgeCurve {
    /// Points along the line, close enough together that a bend stays round.
    func evenPoints(spacing: CGFloat) -> [CGPoint] {
        zip(origins, segments).reduce(into: [start]) { points, piece in
            let (origin, segment) = piece
            let length = origin.distance(to: segment.control1) + segment.control1.distance(to: segment.control2) + segment.control2.distance(to: segment.end)
            let count = max(2, min(200, Int((length / spacing).rounded(.up))))
            for step in 1 ... count { points.append(segment.point(from: origin, at: CGFloat(step) / CGFloat(count))) }
        }
    }
}

/// Measures along a line of points.
extension [CGPoint] {
    var length: CGFloat { zip(self, dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) } }

    /// The same line, starting a little later and ending a little earlier.
    func trimmed(start: CGFloat, end: CGFloat) -> [CGPoint] {
        guard count > 1 else { return self }
        let first = Swift.min(start, length / 4)
        return part(from: first, to: Swift.max(length - end, first + 0.5))
    }

    /// The stretch between two distances from the start.
    func part(from start: CGFloat, to end: CGFloat) -> [CGPoint] {
        var (result, passed) = ([CGPoint](), CGFloat(0))
        for (a, b) in zip(self, dropFirst()) {
            let step = a.distance(to: b)
            defer { passed += step }
            guard step > 0, passed + step >= start, passed <= end else { continue }
            if result.isEmpty { result.append(a.moved(toward: b, by: Swift.max(0, (start - passed) / step))) }
            result.append(a.moved(toward: b, by: Swift.min(1, (end - passed) / step)))
        }
        return result.isEmpty ? self : result
    }

    /// How far from its start this line meets another one, and how far from the start of that one the same place is.
    func crossings(with other: [CGPoint]) -> [(here: CGFloat, there: CGFloat)] {
        guard let box, let otherBox = other.box, box.intersects(otherBox) else { return [] }
        let near = other.steps.filter { CGRect(origin: $0.from, size: .zero).including($0.to).insetBy(dx: -0.01, dy: -0.01).intersects(box) }
        var found: [(here: CGFloat, there: CGFloat)] = []
        for (a, b, passed) in steps {
            guard Swift.max(a.x, b.x) >= otherBox.minX, Swift.min(a.x, b.x) <= otherBox.maxX,
                  Swift.max(a.y, b.y) >= otherBox.minY, Swift.min(a.y, b.y) <= otherBox.maxY else { continue }
            for (c, d, otherPassed) in near {
                let across = (b.x - a.x) * (d.y - c.y) - (b.y - a.y) * (d.x - c.x)
                guard abs(across) > 1e-9 else { continue }
                let t = ((c.x - a.x) * (d.y - c.y) - (c.y - a.y) * (d.x - c.x)) / across
                let u = ((c.x - a.x) * (b.y - a.y) - (c.y - a.y) * (b.x - a.x)) / across
                guard (0 ..< 1).contains(t), (0 ..< 1).contains(u) else { continue }
                found.append((passed + a.distance(to: b) * t, otherPassed + c.distance(to: d) * u))
            }
        }
        return found
    }

    /// How far this line runs straight to both sides of a place on it, before it bends or ends. The shorter of the two.
    func straightReach(around place: CGFloat) -> CGFloat {
        let steps = steps
        guard let index = steps.lastIndex(where: { $0.passed <= place }) else { return 0 }
        func angle(_ step: (from: CGPoint, to: CGPoint, passed: CGFloat)) -> CGFloat {
            atan2(step.to.y - step.from.y, step.to.x - step.from.x)
        }
        let heading = angle(steps[index])
        func isStraight(_ step: (from: CGPoint, to: CGPoint, passed: CGFloat)) -> Bool {
            let turn = angle(step) - heading
            return abs(atan2(sin(turn), cos(turn))) < Self.slightTurn
        }
        let last = steps[index...].prefix(while: isStraight).last ?? steps[index]
        let first = steps[...index].reversed().prefix(while: isStraight).last ?? steps[index]
        return Swift.min(place - first.passed, last.passed + last.from.distance(to: last.to) - place)
    }

    /// In radians. The eye still follows a line that turns this much as a straight one.
    private static var slightTurn: CGFloat { 0.12 }

    /// The pieces between the points, each with the way from the start of the line to it.
    private var steps: [(from: CGPoint, to: CGPoint, passed: CGFloat)] {
        zip(self, dropFirst()).reduce(into: []) { steps, piece in
            let passed = steps.last.map { $0.passed + $0.from.distance(to: $0.to) } ?? 0
            steps.append((piece.0, piece.1, passed))
        }
    }

    private var box: CGRect? {
        first.map { first in reduce(CGRect(origin: first, size: .zero)) { $0.including($1) }.insetBy(dx: -0.01, dy: -0.01) }
    }
}
