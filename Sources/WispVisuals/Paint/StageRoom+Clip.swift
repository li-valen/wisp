import CoreGraphics

/// Cuts lines and shapes where the paper for the picture ends. Every painter uses these, so that nobody who shows a stage has to clip.
public extension StageRoom {
    /// Ink may stand a little past the edge of the area, where it is still on the paper.
    var reach: CGRect { area.insetBy(dx: -5, dy: -5) }

    /// The parts of a line that can be seen, each from edge to edge.
    func visible(_ route: [CGPoint]) -> [[CGPoint]] {
        let box = reach
        if route.allSatisfy(box.contains) { return route.count > 1 ? [route] : [] }
        var (parts, part) = ([[CGPoint]](), [CGPoint]())
        for (from, to) in zip(route, route.dropFirst()) {
            guard let (start, end) = Self.cut(from, to, box) else { continue }
            if part.isEmpty { part.append(start) }
            part.append(end)
            // Leaving the paper ends this part, and coming back starts the next one.
            if end != to {
                parts.append(part)
                part = []
            }
        }
        return (parts + [part]).filter { $0.count > 1 }
    }

    /// The part of a closed shape that can be seen. Its cut sides run along the edge.
    func visible(ring: [CGPoint]) -> [CGPoint] {
        let box = reach
        if ring.allSatisfy(box.contains) { return ring }
        let sides: [(inside: (CGPoint) -> Bool, crossing: (CGPoint, CGPoint) -> CGFloat)] = [
            ({ $0.x >= box.minX }, { (box.minX - $0.x) / ($1.x - $0.x) }), ({ $0.x <= box.maxX }, { (box.maxX - $0.x) / ($1.x - $0.x) }),
            ({ $0.y >= box.minY }, { (box.minY - $0.y) / ($1.y - $0.y) }), ({ $0.y <= box.maxY }, { (box.maxY - $0.y) / ($1.y - $0.y) }),
        ]
        return sides.reduce(ring) { ring, side in
            ring.indices.flatMap { index -> [CGPoint] in
                let (from, to) = (ring[index], ring[(index + 1) % ring.count])
                let crossing = side.inside(from) == side.inside(to) ? [] : [Self.mix(from, to, side.crossing(from, to))]
                return (side.inside(from) ? [from] : []) + crossing
            }
        }
    }

    private static func mix(_ from: CGPoint, _ to: CGPoint, _ part: CGFloat) -> CGPoint {
        CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
    }

    /// How much of a straight line lies in a frame.
    static func length(from: CGPoint, to: CGPoint, in frame: CGRect) -> CGFloat {
        guard let (start, end) = cut(from, to, frame) else { return 0 }
        return hypot(end.x - start.x, end.y - start.y)
    }

    /// The part of a straight line that lies in a frame. Nil when it passes by.
    static func part(from: CGPoint, to: CGPoint, in frame: CGRect) -> (CGPoint, CGPoint)? { cut(from, to, frame) }

    /// The part of one side that lies in the box, by the rule of Liang and Barsky. An end that is inside is handed back as it is.
    private static func cut(_ from: CGPoint, _ to: CGPoint, _ box: CGRect) -> (CGPoint, CGPoint)? {
        var (first, last): (CGFloat, CGFloat) = (0, 1)
        let (dx, dy) = (to.x - from.x, to.y - from.y)
        for (step, room) in [(-dx, from.x - box.minX), (dx, box.maxX - from.x), (-dy, from.y - box.minY), (dy, box.maxY - from.y)] {
            if step == 0 {
                if room < 0 { return nil }
            } else if step < 0 {
                first = max(first, room / step)
            } else {
                last = min(last, room / step)
            }
        }
        guard first < last else { return nil }
        return (first > 0 ? mix(from, to, first) : from, last < 1 ? mix(from, to, last) : to)
    }
}
