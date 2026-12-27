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
        let (bend, shift) = (bend * link.way, shift * link.way)
        let length = (end - start).norm
        let rise = bend * max(DiagramMetrics.bendRise, length * DiagramMetrics.bendRisePart)
        let aside = (end - start).unit.turnedLeft * (shift + DiagramMetrics.bendShift * max(-2, min(2, bend)))
        let whole = DiagramRoute(from: start + aside, to: end + aside, rise: rise)
        let middle = DiagramRoute(from: start, to: end, rise: rise)
        let first = exit(of: whole, from: boxes[link.from], or: middle)
        let last = exit(of: whole.reversed, from: boxes[link.to], or: middle.reversed)
        guard whole.length - last - first > 1 else { return whole.trimmed(from: whole.length * 0.3, to: whole.length * 0.7) }
        return whole.trimmed(from: first, to: whole.length - last)
    }

    /// How far along `route` the room around `box` ends. A lane that passes beside the box ends where `middle` would.
    private func exit(of route: DiagramRoute, from box: CGRect, or middle: DiagramRoute) -> CGFloat {
        let room = DiagramMetrics.objectRoom
        guard let start = route.points.first, box.distance(to: start) < room else {
            return route == middle ? 0 : exit(of: middle, from: box, or: middle)
        }
        guard let next = route.points.indices.first(where: { box.distance(to: route.points[$0]) >= room }), next > 0 else {
            return route.length * 0.3
        }
        let before = DiagramRoute(Array(route.points.prefix(next))).length
        var (low, high) = (before, before + (route.points[next] - route.points[next - 1]).norm)
        for _ in 0 ..< 24 {
            let half = (low + high) / 2
            if box.distance(to: route.point(at: half)) < room { low = half } else { high = half }
        }
        return high
    }

    private func isClear(_ route: DiagramRoute, of link: DiagramLink) -> Bool {
        let line = DiagramObstacle(route.points, radius: DiagramMetrics.line / 2)
        return boxes.indices.allSatisfy { index in
            guard index != link.from, index != link.to else { return true }
            return line.distance(to: boxes[index], limit: DiagramMetrics.bypass) >= DiagramMetrics.bypass
        }
    }

    // MARK: Lanes

    /// How far a map is beside the shared path, to its left. Labels between two lanes push them apart.
    private func laneShift(of link: DiagramLink, in group: [DiagramLink]) -> CGFloat {
        guard group.count > 1 else { return 0 }
        let normal = (middles[link.pair.second] - middles[link.pair.first]).unit.turnedLeft
        func room(for link: DiagramLink, onTheLeft: Bool) -> CGFloat {
            guard let label = link.label, (link.side * link.way > 0) == onTheLeft else { return 0 }
            let depth = abs(normal.x) * label.width + abs(normal.y) * label.height
            return depth + DiagramMetrics.labelGap + DiagramMetrics.clearance + 2 * DiagramMetrics.line
        }
        let gaps = zip(group, group.dropFirst()).map { left, right in
            max(DiagramMetrics.laneGap, room(for: left, onTheLeft: false) + room(for: right, onTheLeft: true))
        }
        return gaps.reduce(0, +) / 2 - gaps.prefix(link.lane).reduce(0, +)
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
        let right = (edge(from.row ... gap, \.maxX).max() ?? boxes[link.from].maxX) + DiagramMetrics.connectingMargin
        let left = (edge(gap + 1 ... to.row, \.minX).min() ?? boxes[link.to].minX) - DiagramMetrics.connectingMargin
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
