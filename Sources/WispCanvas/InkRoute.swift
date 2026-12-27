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

    /// The same line, ending a little earlier.
    func droppingEnd(_ length: CGFloat) -> [CGPoint] {
        guard length > 0, count > 1 else { return self }
        return part(from: 0, to: Swift.max(self.length - length, 0.5))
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

    /// How far from its start this line meets another one.
    func crossings(with other: [CGPoint]) -> [CGFloat] {
        guard let box, let otherBox = other.box, box.intersects(otherBox) else { return [] }
        let near = zip(other, other.dropFirst()).filter { CGRect(origin: $0.0, size: .zero).including($0.1).insetBy(dx: -0.01, dy: -0.01).intersects(box) }
        var (found, passed) = ([CGFloat](), CGFloat(0))
        for (a, b) in zip(self, dropFirst()) {
            let step = a.distance(to: b)
            defer { passed += step }
            guard Swift.max(a.x, b.x) >= otherBox.minX, Swift.min(a.x, b.x) <= otherBox.maxX,
                  Swift.max(a.y, b.y) >= otherBox.minY, Swift.min(a.y, b.y) <= otherBox.maxY else { continue }
            for (c, d) in near {
                let across = (b.x - a.x) * (d.y - c.y) - (b.y - a.y) * (d.x - c.x)
                guard abs(across) > 1e-9 else { continue }
                let t = ((c.x - a.x) * (d.y - c.y) - (c.y - a.y) * (d.x - c.x)) / across
                let u = ((c.x - a.x) * (b.y - a.y) - (c.y - a.y) * (b.x - a.x)) / across
                if (0 ..< 1).contains(t), (0 ..< 1).contains(u) { found.append(passed + step * t) }
            }
        }
        return found
    }

    private var box: CGRect? {
        first.map { first in reduce(CGRect(origin: first, size: .zero)) { $0.including($1) }.insetBy(dx: -0.01, dy: -0.01) }
    }
}
