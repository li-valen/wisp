import CoreGraphics

extension LayerGraph {
    /// The layers of the two ends of a link.
    func layers(ofLink link: Int) -> ClosedRange<Int> {
        items[chains[link][0]].layer ... items[chains[link][chains[link].count - 1]].layer
    }

    /// Where a flow can be folded. `places` are the items' places across the flow.
    func folds(places: [CGFloat]) -> [FoldableFlow.Fold] {
        guard part.groups.isEmpty else { return [] }
        let nodeLayers = layers.indices.filter { !isLabelLayer[$0] }
        return zip(nodeLayers, nodeLayers.dropFirst()).compactMap { end, start in
            let (last, first) = (layers[end].filter { items[$0].role == .node }, layers[start].filter { items[$0].role == .node })
            guard last.count == 1, first.count == 1 else { return nil }
            let crossing = chains.indices.filter { layers(ofLink: $0).lowerBound <= end && layers(ofLink: $0).upperBound >= start }
            let joints = crossing.filter { chains[$0].first == last[0] && chains[$0].last == first[0] }
            guard joints.count == 1, !isReversed[joints[0]], part.loops[last[0]] == nil else { return nil }
            let bridges = crossing.filter { $0 != joints[0] }
            guard bridges.allSatisfy({ isOpenBetweenRows($0, places: places) }) else { return nil }
            return FoldableFlow.Fold(end: end, start: start, from: last[0], to: first[0], link: joints[0], bridges: bridges)
        }
    }

    /// True when nothing is in the way from the first end of a link down to the gap, and from the gap down to its last end.
    private func isOpenBetweenRows(_ link: Int, places: [CGFloat]) -> Bool {
        let (first, last) = (chains[link][0], chains[link][chains[link].count - 1])
        func others(_ node: Int) -> [Int] { layers[items[node].layer].filter { items[$0].role == .node && $0 != node } }
        let isTaken = chains.indices.contains { chains[$0][0] == first && returnsFromBelow($0, places: places) }
        return part.loops[first] == nil && !isTaken && others(first).allSatisfy { places[$0] < places[first] }
            && others(last).allSatisfy { places[$0] > places[last] }
    }
}

/// A line from a node in one row to a node in the next, by way of the gap between the two.
struct Bridge {
    private static let lane: CGFloat = 14
    private static let air: CGFloat = 17
    private static let corner: CGFloat = 12
    /// How far beside the joining line it runs when both use the same side of a node.
    private static let step: CGFloat = 16

    let graph: LayerGraph
    let fold: FoldableFlow.Fold
    /// The nodes in their rows.
    let nodes: [LaidOutBoard.Node]
    let gapStart: CGFloat

    private var axis: FlowAxis { graph.axis }

    /// How far apart the rows have to be for all the bridges of a fold.
    static func room(for fold: FoldableFlow.Fold, in graph: LayerGraph) -> CGFloat {
        let bridges = fold.bridges.filter { graph.part.links[$0].id != nil }
        return bridges.isEmpty ? 0 : air * 2 + bridges.map { lane + labelRoom($0, graph) }.reduce(0, +)
    }

    private static func labelRoom(_ link: Int, _ graph: LayerGraph) -> CGFloat {
        graph.part.links[link].label.map { graph.axis.cross($0.size) + LayerGraph.labelGap } ?? 0
    }

    func edge(_ link: Int, id: Board.Edge.ID) -> LaidOutBoard.Edge {
        let chain = graph.chains[link]
        let (first, last) = (chain[0], chain[chain.count - 1])
        let way: CGFloat = main(last) >= main(first) ? 1 : -1
        let start = port(first, offset: first == fold.from ? way * Self.step : 0, side: 1)
        let end = port(last, offset: last == fold.to ? -way * Self.step : 0, side: -1)
        let cross = lane(of: link)
        let curve = Self.curve(from: start, to: end, along: cross, axis: axis)
        let label = graph.part.links[link].label.map { label -> LaidOutBoard.Label in
            let near = start.main + way * (Self.corner + 6)
            let main = way > 0 ? near : near - axis.main(label.size)
            return label.label(at: axis.point(
                main, axis == .right ? cross - LayerGraph.labelGap - label.size.height : cross + LayerGraph.labelGap
            ))
        }
        return LaidOutBoard.Edge(id: id, curve: graph.isReversed[link] ? curve.reversed : curve, label: label)
    }

    /// Places along the lane of a bridge, from the end where its label is now to the other one.
    static func places(for label: LaidOutBoard.Label, along curve: EdgeCurve, axis: FlowAxis) -> [LaidOutBoard.Label] {
        let ends = [curve.start, curve.end].map { axis == .right ? $0.x : $0.y }
        let (first, length) = (axis == .right ? label.frame.minX : label.frame.minY, axis.main(label.frame.size))
        let (low, high) = (min(ends[0], ends[1]) + corner, max(ends[0], ends[1]) - corner - length)
        let steps = high > low ? stride(from: low, through: high, by: 12).sorted { abs($0 - first) < abs($1 - first) } : []
        return ([first] + steps).map { main in
            LaidOutBoard.Label(text: label.text, frame: CGRect(
                origin: axis == .right ? CGPoint(x: main, y: label.frame.minY) : CGPoint(x: label.frame.minX, y: main), size: label.frame.size
            ))
        }
    }

    private func main(_ node: Int) -> CGFloat { axis == .right ? nodes[node].frame.midX : nodes[node].frame.midY }

    /// The place on the border of a node that faces the gap.
    private func port(_ node: Int, offset: CGFloat, side: CGFloat) -> (main: CGFloat, cross: CGFloat) {
        let placed = nodes[node]
        let (long, broad) = (axis.main(placed.frame.size) / 2, axis.cross(placed.frame.size) / 2)
        let reach = placed.shape.reach(half: broad, across: long, offset: offset)
        return (main(node) + offset, (axis == .right ? placed.frame.midY : placed.frame.midX) + side * reach)
    }

    /// Each bridge has a lane of its own.
    private func lane(of link: Int) -> CGFloat {
        let before = fold.bridges.filter { graph.part.links[$0].id != nil }.prefix { $0 != link }
        let start = gapStart + Self.air + before.map { Self.lane + Self.labelRoom($0, graph) }.reduce(0, +)
        return start + Self.lane / 2 + (axis == .right ? Self.labelRoom(link, graph) : 0)
    }

    private static func curve(
        from start: (main: CGFloat, cross: CGFloat), to end: (main: CGFloat, cross: CGFloat), along lane: CGFloat, axis: FlowAxis
    ) -> EdgeCurve {
        let first = axis.point(start.main, start.cross)
        let last = axis.point(end.main, end.cross)
        let distance = end.main - start.main
        guard abs(distance) > 2 else { return EdgeCurve(start: first, segments: [.line(from: first, to: last)]) }
        let way: CGFloat = distance > 0 ? 1 : -1
        let round = min(corner, abs(distance) / 2, max(lane - start.cross, 0), max(end.cross - lane, 0))
        let bend = round * 0.4477
        let (a, b) = (axis.point(start.main, lane - round), axis.point(start.main + way * round, lane))
        let (c, d) = (axis.point(end.main - way * round, lane), axis.point(end.main, lane + round))
        return EdgeCurve(start: first, segments: [
            .line(from: first, to: a),
            .init(control1: axis.point(start.main, lane - bend), control2: axis.point(start.main + way * bend, lane), end: b),
            .line(from: b, to: c),
            .init(control1: axis.point(end.main - way * bend, lane), control2: axis.point(end.main, lane + bend), end: d),
            .line(from: d, to: last),
        ])
    }
}
