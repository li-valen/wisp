import CoreGraphics

/// Finds the way of every arrow, from the edge of one label to the edge of the other.
struct DiagramRouter {
    struct Routed {
        let link: DiagramLink
        let route: DiagramRoute
        /// False when the arrow comes too close to an object that is not one of its ends.
        let isClear: Bool
    }

    let cells: [DiagramCells.Cell]
    let middles: [CGPoint]
    let boxes: [CGRect]
    let links: [DiagramLink]
    /// How far connecting maps swing out, where 1 is as usual.
    var swing: CGFloat = 1

    /// The row above the gap that a connecting map runs through.
    static func connectingGap(from: Int, to: Int) -> Int { (from + to - 1) / 2 }

    static func loopReach(level: Int) -> CGFloat { DiagramMetrics.loopReach * (1 + 0.95 * CGFloat(level)) }

    func routes() -> [Routed] {
        let direct = links.filter { $0.path == .direct }
        let groups = Dictionary(grouping: direct, by: \.pair)
        let bends = groups.mapValues { group in bend(of: group, among: Array(groups.keys)) }
        return links.map { link in
            switch link.path {
            case let .loop(side, level):
                return Routed(link: link, route: loop(on: link.from, side, level: level), isClear: true)
            case .connecting:
                let route = connecting(link)
                return Routed(link: link, route: route, isClear: isClear(route, of: link))
            case .direct:
                let route = route(link, bend: bends[link.pair] ?? 0, shift: laneShift(of: link, in: groups[link.pair] ?? [link]))
                return Routed(link: link, route: route, isClear: isClear(route, of: link))
            }
        }
    }

    // MARK: Straight and bent

    /// The bend of the maps that share a path. They keep the bend that was asked for, unless an object is in the way.
    private func bend(of group: [DiagramLink], among pairs: [DiagramPair]) -> CGFloat {
        guard let link = group.first else { return 0 }
        let asked = link.pair.bend
        let taken = pairs.filter { $0.hasSameEnds(as: link.pair) && $0 != link.pair }.map(\.bend)
        let steps: [CGFloat] = [1, 1.5, 2, 2.5, 3, 4]
        // Without a bend of its own, the arrow swings to the side of its label first.
        let first = link.side * link.way
        let tries = asked == 0
            ? [0] + steps.flatMap { [$0 * first, -$0 * first] }
            : [asked] + steps.map { asked + $0 * 0.75 * (asked > 0 ? 1 : -1) }
        let open = tries.filter { bend in !taken.contains { abs($0 - bend) < 0.7 } }
        return open.first { bend in
            group.allSatisfy { isClear(route($0, bend: bend, shift: laneShift(of: $0, in: group)), of: $0) }
        } ?? asked
    }

    /// `bend` and `shift` are to the left of the arrow that runs from the earlier object to the later one.
    private func route(_ link: DiagramLink, bend: CGFloat, shift: CGFloat) -> DiagramRoute {
        let (start, end) = (middles[link.from], middles[link.to])
        let left = (end - start).unit.turnedLeft
        let (bend, shift) = (bend * link.way, shift * link.way)
        let foot = foot(of: link, shift: shift, left: left)
        let rise = bend * max(DiagramMetrics.bendRise, (end - start).norm * DiagramMetrics.bendRisePart) + shift - foot
        let aside = left * (foot + DiagramMetrics.bendShift * max(-2, min(2, bend)))
        let whole = DiagramRoute(from: start + aside, to: end + aside, rise: rise)
        let (first, last) = (Self.exit(of: whole, from: boxes[link.from]), Self.exit(of: whole.reversed, from: boxes[link.to]))
        guard whole.length - last - first > 1 else { return whole.trimmed(from: whole.length * 0.3, to: whole.length * 0.7) }
        return whole.trimmed(from: first, to: whole.length - last)
    }

    /// How far along `route` the room around `box` ends.
    ///
    /// A lane may pass beside the box instead of through it. It then ends as far past the edge of the box as the others do,
    /// which keeps the tips of parallel arrows in line.
    private static func exit(of route: DiagramRoute, from box: CGRect) -> CGFloat {
        let step = route.length / 32
        let distances = (0 ... 20).map { box.separation(from: route.point(at: CGFloat($0) * step)) }
        guard let least = distances.min(), let nearest = distances.lastIndex(where: { $0 <= least + 0.001 }) else { return 0 }
        let room = hypot(least, DiagramMetrics.objectRoom)
        guard let outside = distances.indices.first(where: { $0 > nearest && distances[$0] >= room }) else { return route.length * 0.3 }
        var (low, high) = (CGFloat(outside - 1) * step, CGFloat(outside) * step)
        for _ in 0 ..< 20 {
            let half = (low + high) / 2
            if box.separation(from: route.point(at: half)) < room { low = half } else { high = half }
        }
        return high
    }

    private func isClear(_ route: DiagramRoute, of link: DiagramLink) -> Bool {
        let line = DiagramObstacle(route.points, radius: DiagramMetrics.line / 2)
        return boxes.indices.allSatisfy { index in
            guard index != link.from, index != link.to else { return true }
            return line.separation(from: boxes[index], limit: DiagramMetrics.bypass) >= DiagramMetrics.bypass
        }
    }

    // MARK: Lanes

    /// How far a map is beside the shared path, to its left. Labels between two lanes push them apart.
    private func laneShift(of link: DiagramLink, in group: [DiagramLink]) -> CGFloat {
        guard group.count > 1 else { return 0 }
        let normal = (middles[link.pair.second] - middles[link.pair.first]).unit.turnedLeft
        /// How much the label and the sign of a map need on one of its sides.
        func room(for link: DiagramLink, onTheLeft: Bool) -> CGFloat {
            let isLabelSide = (link.side * link.way > 0) == onTheLeft
            let label = isLabelSide ? link.label.map { abs(normal.x) * $0.width + abs(normal.y) * $0.height + DiagramMetrics.labelGap } : nil
            // The sign goes on the side that the label leaves free.
            let sign = (link.label == nil) == isLabelSide ? link.sign.map { abs(normal.x) * $0.width + abs(normal.y) * $0.height + DiagramMetrics.signGap } : nil
            return (label ?? 0) + (sign ?? 0)
        }
        let gaps = zip(group, group.dropFirst()).map { left, right in
            let inner = room(for: left, onTheLeft: false) + room(for: right, onTheLeft: true)
            let lines = DiagramMetrics.halfWidth(left.map.kind) + DiagramMetrics.halfWidth(right.map.kind)
            return max(DiagramMetrics.laneGap, inner > 0 ? inner + lines + DiagramMetrics.clearance + 1 : 0)
        }
        return gaps.reduce(0, +) / 2 - gaps.prefix(link.lane).reduce(0, +)
    }

    /// How far beside the middle of its objects a lane starts and ends. A lane that would pass far outside of them bows out
    /// instead, and comes back to the object.
    private func foot(of link: DiagramLink, shift: CGFloat, left: CGPoint) -> CGFloat {
        let reach = [link.from, link.to].map { abs(left.x) * boxes[$0].width / 2 + abs(left.y) * boxes[$0].height / 2 }.min() ?? 0
        guard abs(shift) > reach + 1.4 * DiagramMetrics.objectRoom else { return shift }
        let place = abs(CGFloat(link.lane) - CGFloat(link.lanes - 1) / 2) * DiagramMetrics.laneGap
        return max(-max(reach, place), min(max(reach, place), shift))
    }

    // MARK: Loops and connecting maps

    private func loop(on object: Int, _ side: LoopSide, level: Int) -> DiagramRoute {
        let (out, box, spread) = (side.out, boxes[object], 1 + 0.6 * CGFloat(level))
        let along = CGPoint(x: -out.y, y: out.x)
        let middle = CGPoint(x: box.midX, y: box.midY)
        let edge = abs(out.x) * box.width / 2 + abs(out.y) * box.height / 2 + DiagramMetrics.objectRoom
        let foot = middle + out * edge
        let top = out * (Self.loopReach(level: level) / 0.75)
        let (near, far) = (along * (DiagramMetrics.loopFoot * spread), along * (DiagramMetrics.loopWidth * spread))
        return DiagramRoute(cubic: foot - near, foot - far + top, foot + far + top, foot + near, pieces: 44)
    }

    /// Out to the right, down past the ends of the rows, back between two rows, down again and in from the left.
    private func connecting(_ link: DiagramLink) -> DiagramRoute {
        let (from, to) = (cells[link.from], cells[link.to])
        let gap = Self.connectingGap(from: from.row, to: to.row)
        func edge(_ rows: ClosedRange<Int>, _ side: (CGRect) -> CGFloat) -> [CGFloat] {
            zip(cells, boxes).filter { rows.contains($0.0.row) }.map { side($0.1) }
        }
        let right = (edge(from.row ... gap, \.maxX).max() ?? boxes[link.from].maxX) + DiagramMetrics.connectingRight * swing
        let left = (edge(gap + 1 ... to.row, \.minX).min() ?? boxes[link.to].minX) - DiagramMetrics.connectingLeft * swing
        let above = edge(gap ... gap, \.maxY).max() ?? middles[link.from].y
        let below = edge(gap + 1 ... gap + 1, \.minY).min() ?? middles[link.to].y
        let start = CGPoint(x: boxes[link.from].maxX + DiagramMetrics.objectRoom, y: middles[link.from].y)
        let end = CGPoint(x: boxes[link.to].minX - DiagramMetrics.objectRoom, y: middles[link.to].y)
        let y = (above + below) / 2
        return DiagramRoute(corners: [
            start, CGPoint(x: right, y: start.y), CGPoint(x: right, y: y), CGPoint(x: left, y: y), CGPoint(x: left, y: end.y), end,
        ], radius: DiagramMetrics.connectingRadius)
    }
}

private extension DiagramRoute {
    var reversed: DiagramRoute { DiagramRoute(points.reversed()) }
}
