import CoreGraphics

/// Finds where arrows cross, and which of the two stays whole.
struct DiagramCrossings {
    private struct Crossing {
        let first: Int
        let second: Int
        /// How far along each arrow, and the sine of the angle between them.
        let firstAt: CGFloat
        let secondAt: CGFloat
        let sine: CGFloat
    }

    let routed: [DiagramRouter.Routed]
    let cells: [DiagramCells.Cell]

    /// The gaps of every arrow, in the order of `routed`.
    func cuts() -> [[LaidOutDiagram.Cut]] {
        let crossings = crossings()
        let nearness = nearness(of: Set(crossings.flatMap { [$0.first, $0.second] }))
        return crossings.reduce(into: Array(repeating: [], count: routed.count)) { cuts, crossing in
            let isFirstBelow = isFirstBelow(crossing, nearness)
            let (under, over) = isFirstBelow ? (crossing.first, crossing.second) : (crossing.second, crossing.first)
            let (at, overAt) = isFirstBelow ? (crossing.firstAt, crossing.secondAt) : (crossing.secondAt, crossing.firstAt)
            let isDouble = routed[over].link.map.kind == .equal
            let half = isDouble ? DiagramMetrics.equalOffset + DiagramMetrics.equalLine / 2 : DiagramMetrics.line / 2
            cuts[under].append(LaidOutDiagram.Cut(
                at: at / routed[under].route.length, reach: (half + DiagramMetrics.crossingGap) / max(crossing.sine, 0.4),
                over: routed[over].link.map.id, overAt: overAt / routed[over].route.length
            ))
        }
    }

    // MARK: Above and below

    /// The arrows of one face of a cube cross those of another. The face further down is the nearer one and stays whole.
    /// Everywhere else the later map passes over the earlier one, as if it was drawn on top.
    private func isFirstBelow(_ crossing: Crossing, _ nearness: [Int: CGPoint]) -> Bool {
        let (first, second) = (nearness[crossing.first] ?? .zero, nearness[crossing.second] ?? .zero)
        let isBelow = abs(first.y - second.y) > 0.01 ? first.y < second.y : abs(first.x - second.x) > 0.01 ? first.x < second.x : true
        // A gap in a head would spoil it, so an arrow that is crossed there goes on top.
        func isAtAnEnd(_ index: Int, _ at: CGFloat) -> Bool {
            let room = DiagramMetrics.headsLength(routed[index].link.map.kind) + 2 * DiagramMetrics.crossingGap
            return at > routed[index].route.length - room || at < DiagramMetrics.tailLength
        }
        let (isFirstAtEnd, isSecondAtEnd) = (isAtAnEnd(crossing.first, crossing.firstAt), isAtAnEnd(crossing.second, crossing.secondAt))
        return isFirstAtEnd == isSecondAtEnd ? isBelow : isSecondAtEnd
    }

    /// The middle of the objects of each arrow, together with all crossing arrows it is connected to.
    private func nearness(of arrows: Set<Int>) -> [Int: CGPoint] {
        let ordered = arrows.sorted()
        let groups = ordered.reduce(into: [(arrows: [Int], objects: Set<Int>)]()) { groups, index in
            let ends: Set = [routed[index].link.from, routed[index].link.to]
            let joined = groups.filter { !$0.objects.isDisjoint(with: ends) }
            groups.removeAll { !$0.objects.isDisjoint(with: ends) }
            groups.append((joined.flatMap(\.arrows) + [index], joined.reduce(ends) { $0.union($1.objects) }))
        }
        return groups.reduce(into: [:]) { nearness, group in
            let sum = group.objects.sorted().map { CGPoint(x: cells[$0].col, y: cells[$0].row) }.reduce(.zero, +)
            for arrow in group.arrows { nearness[arrow] = sum * (1 / CGFloat(group.objects.count)) }
        }
    }

    // MARK: Finding them

    private func crossings() -> [Crossing] {
        let boxes = routed.map { $0.route.points.bounds.insetBy(dx: -0.5, dy: -0.5) }
        return routed.indices.flatMap { first in
            routed.indices.dropFirst(first + 1).flatMap { second in
                boxes[first].intersects(boxes[second]) ? crossings(first, second) : []
            }
        }
    }

    private func crossings(_ first: Int, _ second: Int) -> [Crossing] {
        let (a, b) = (routed[first].route.points, routed[second].route.points)
        var (found, along) = ([Crossing](), CGFloat(0))
        for (p, q) in zip(a, a.dropFirst()) {
            var across: CGFloat = 0
            for (r, s) in zip(b, b.dropFirst()) {
                if let (t, u) = Self.meeting(p, q, r, s) {
                    found.append(Crossing(
                        first: first, second: second, firstAt: along + t * (q - p).norm, secondAt: across + u * (s - r).norm,
                        sine: abs((q - p).unit.cross((s - r).unit))
                    ))
                }
                across += (s - r).norm
            }
            along += (q - p).norm
        }
        // Two short pieces that meet at the crossing would count it twice.
        return found.reduce(into: []) { kept, next in
            if !kept.contains(where: { abs($0.firstAt - next.firstAt) < 2 }) { kept.append(next) }
        }
    }

    /// Where two pieces cross, as a part of each, or nil when they do not.
    private static func meeting(_ p: CGPoint, _ q: CGPoint, _ r: CGPoint, _ s: CGPoint) -> (CGFloat, CGFloat)? {
        let (a, b) = (q - p, s - r)
        let turn = a.cross(b)
        guard abs(turn) > 1e-9 else { return nil }
        let (t, u) = ((r - p).cross(b) / turn, (r - p).cross(a) / turn)
        return (0 ... 1).contains(t) && (0 ... 1).contains(u) ? (t, u) : nil
    }
}
