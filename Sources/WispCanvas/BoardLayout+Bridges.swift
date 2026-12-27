import CoreGraphics

extension LayerGraph {
    /// The layers of the two ends of a link.
    func layers(ofLink link: Int) -> ClosedRange<Int> {
        items[chains[link][0]].layer ... items[chains[link][chains[link].count - 1]].layer
    }

    /// Where a flow can be folded. `places` are the items' places across the flow.
    func folds(places: [CGFloat]) -> [FoldableFlow.Fold] {
        let nodeLayers = layers.indices.filter { !isLabelLayer[$0] }
        let groupLayers = part.groups.indices.map { FlowRouter.layers(of: $0, in: self) }
        let turned = chains.indices.filter { turnSide(ofLink: $0, places: places) == 1 }
        let taken = Set(turned.flatMap { [chains[$0][0], chains[$0][chains[$0].count - 1]] })
        return zip(nodeLayers, nodeLayers.dropFirst()).compactMap { end, start in
            guard !groupLayers.contains(where: { $0.lowerBound <= end && $0.upperBound >= start }) else { return nil }
            let crossing = chains.indices.filter { layers(ofLink: $0).lowerBound <= end && layers(ofLink: $0).upperBound >= start }
            let joints = crossing.filter { layers(ofLink: $0) == end ... start && !isReversed[$0] }
            let open = crossing.allSatisfy { isOpenBetweenRows($0, places: places, taken: taken) }
            guard open, let joint = joints.first, joints.count == 1 else { return nil }
            let (from, to) = (chains[joint][0], chains[joint][chains[joint].count - 1])
            return FoldableFlow.Fold(end: end, start: start, from: from, to: to, link: joint, bridges: crossing.filter { $0 != joint })
        }
    }

    /// True when nothing is in the way from the first end of a link down to the gap, and from the gap down to its last end.
    private func isOpenBetweenRows(_ link: Int, places: [CGFloat], taken: Set<Int>) -> Bool {
        let (first, last) = (chains[link][0], chains[link][chains[link].count - 1])
        func others(_ node: Int) -> [Int] { layers[items[node].layer].filter { items[$0].role == .node && $0 != node } }
        return part.loops[first] == nil && !taken.contains(first) && others(first).allSatisfy { places[$0] < places[first] }
            && others(last).allSatisfy { places[$0] > places[last] }
    }
}

/// A line from a node in one row to a node in the next, by way of the gap between the two.
struct Bridge {
    private static let lane: CGFloat = 14
    private static let air: CGFloat = 13
    /// Room for an arrowhead and the bend before it.
    private static let approach: CGFloat = 25
    private static let corner: CGFloat = 14
    /// How far beside each other two lines are when they use the same side of a node.
    private static let step: CGFloat = 14

    let graph: LayerGraph
    let fold: FoldableFlow.Fold
    /// The nodes in their rows.
    let nodes: [LaidOutBoard.Node]
    let gapStart: CGFloat

    private var axis: FlowAxis { graph.axis }

    /// The lines of a fold from the first lane to the last. The one back to the start of the row comes before lines that
    /// leave the same node and after all others, which is how they cross least.
    private static func lanes(of fold: FoldableFlow.Fold, in graph: LayerGraph) -> [Int] {
        let drawn = fold.bridges.filter { graph.part.links[$0].isDrawn }
        let after = drawn.filter { graph.chains[$0][0] == fold.from }
        return drawn.filter { !after.contains($0) } + [fold.link] + after
    }

    /// How far apart the rows have to be for all the lines of a fold.
    static func room(for fold: FoldableFlow.Fold, in graph: LayerGraph) -> CGFloat {
        air + approach + lanes(of: fold, in: graph).map { lane + labelRoom($0, graph) }.reduce(0, +)
    }

    private static func labelRoom(_ link: Int, _ graph: LayerGraph) -> CGFloat {
        graph.part.links[link].label.map { graph.axis.cross($0.size) + LayerGraph.labelGap } ?? 0
    }

    func edge(_ link: Int, _ edge: LaidOutBoard.Edge) -> LaidOutBoard.Edge {
        let chain = graph.chains[link]
        let (first, last) = (chain[0], chain[chain.count - 1])
        let lanes = Self.lanes(of: fold, in: graph)
        // Lines that share a side of a node stand next to each other on it.
        let starts = lanes.filter { graph.chains[$0][0] == first }
        let ends = lanes.filter { graph.chains[$0][graph.chains[$0].count - 1] == last }
        let shift = (link == fold.link && starts.count == 1 && ends.count == 1) ? straightShift(first, last) : 0
        let start = port(first, offset: offset(of: link, among: starts) + shift, side: 1)
        let end = port(last, offset: offset(of: link, among: ends), side: -1)
        let cross = lane(of: link, in: lanes)
        let curve = EdgeCurve.rounded(through: [
            axis.point(start.main, start.cross), axis.point(start.main, cross), axis.point(end.main, cross), axis.point(end.main, end.cross),
        ], corner: Self.corner)
        let label = graph.part.links[link].label.map { label -> LaidOutBoard.Label in
            let way: CGFloat = end.main >= start.main ? 1 : -1
            let near = start.main + way * 10
            return label.label(at: axis.point(
                way > 0 ? near : near - axis.main(label.size),
                axis == .right ? cross - LayerGraph.labelGap - label.size.height : cross + LayerGraph.labelGap
            ))
        }
        return edge.with(curve: graph.isReversed[link] ? curve.reversed : curve, label: label)
    }

    /// A row that starts nearly under the end of the last one is joined by a straight line.
    private func straightShift(_ first: Int, _ last: Int) -> CGFloat {
        let step = main(last) - main(first)
        return abs(step) <= axis.main(nodes[first].frame.size) * 0.3 ? step : 0
    }

    private func offset(of link: Int, among links: [Int]) -> CGFloat {
        (CGFloat(links.firstIndex(of: link) ?? 0) - CGFloat(links.count - 1) / 2) * Self.step
    }

    /// Places along the lane of a line, from the end where its label is now to the other one.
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

    /// Each line has a lane of its own.
    private func lane(of link: Int, in lanes: [Int]) -> CGFloat {
        let before = lanes.prefix { $0 != link }
        let start = gapStart + Self.air + before.map { Self.lane + Self.labelRoom($0, graph) }.reduce(0, +)
        return start + Self.lane / 2 + (axis == .right ? Self.labelRoom(link, graph) : 0)
    }
}
