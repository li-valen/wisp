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
    private static let corner: CGFloat = 13
    /// Where the label of a line that leaves a decision may start, counted from the node.
    private static let nearNode: [CGFloat] = [5, 9, 13, 17, 21]
    private static let labelStep: CGFloat = 12
    /// From the start of a lane to its label.
    private static let labelInset: CGFloat = 10

    let graph: LayerGraph
    let lanes: BridgeLanes
    /// The nodes in their rows.
    let nodes: [LaidOutBoard.Node]
    let gapStart: CGFloat

    private var axis: FlowAxis { graph.axis }

    func edge(_ link: Int, _ edge: LaidOutBoard.Edge) -> LaidOutBoard.Edge {
        guard let lane = lanes.lane(of: link) else { return edge }
        let chain = graph.chains[link]
        let (start, end) = (port(chain[0], main: lane.start, side: 1), port(chain[chain.count - 1], main: lane.end, side: -1))
        let cross = gapStart + lane.depth
        let curve = EdgeCurve.rounded(through: [
            axis.point(lane.start, start), axis.point(lane.start, cross), axis.point(lane.end, cross), axis.point(lane.end, end),
        ], corner: Self.corner)
        let label = graph.part.links[link].label.map { label -> LaidOutBoard.Label in
            let way: CGFloat = lane.end >= lane.start ? 1 : -1
            let near = lane.start + way * Self.labelInset
            return label.label(at: axis.point(
                way > 0 ? near : near - axis.main(label.size),
                axis == .right ? cross - LayerGraph.labelGap - label.size.height : cross + LayerGraph.labelGap
            ))
        }
        return edge.with(curve: graph.isReversed[link] ? curve.reversed : curve, label: label)
    }

    /// Where the line meets the border of a node that faces the gap.
    private func port(_ node: Int, main: CGFloat, side: CGFloat) -> CGFloat {
        let (placed, middle) = (nodes[node], nodes[node].frame.center)
        let (long, broad) = (axis.main(placed.frame.size) / 2, axis.cross(placed.frame.size) / 2)
        let reach = placed.shape.reach(half: broad, across: long, offset: main - (axis == .right ? middle.x : middle.y))
        return (axis == .right ? middle.y : middle.x) + side * reach
    }

    // MARK: Labels

    /// Places for a label, best first. The answers of a decision are read together, so theirs go right beside it.
    func places(for label: LaidOutBoard.Label, of link: Int, along curve: EdgeCurve) -> [LaidOutBoard.Label] {
        let isAnswer = graph.part.nodes[graph.part.links[link].from].node.kind == .decision
        return (isAnswer ? Self.places(for: label, atStartOf: curve) : []) + places(for: label, alongLaneOf: curve)
    }

    /// Beside the first straight stretch of a line, on the side it turns to and then on the other.
    private static func places(for label: LaidOutBoard.Label, atStartOf curve: EdgeCurve) -> [LaidOutBoard.Label] {
        guard let first = curve.segments.first?.end else { return [] }
        let (start, size) = (curve.start, label.frame.size)
        let isUpright = abs(first.y - start.y) > abs(first.x - start.x)
        /// The near side of the label, given where it starts and which way it goes from there.
        func side(_ from: CGFloat, _ way: CGFloat, _ distance: CGFloat, _ length: CGFloat) -> CGFloat {
            way > 0 ? from + distance : from - distance - length
        }
        let ahead: CGFloat = (isUpright ? first.y > start.y : first.x > start.x) ? 1 : -1
        // Next to an upright line, or above a level one.
        let beside: CGFloat = isUpright && curve.end.x >= start.x ? 1 : -1
        return [beside, -beside].flatMap { beside in
            nearNode.map { distance in
                let origin = isUpright
                    ? CGPoint(x: side(start.x, beside, LayerGraph.labelGap, size.width), y: side(start.y, ahead, distance, size.height))
                    : CGPoint(x: side(start.x, ahead, distance, size.width), y: side(start.y, beside, LayerGraph.labelGap, size.height))
                return LaidOutBoard.Label(text: label.text, frame: CGRect(origin: origin, size: size))
            }
        }
    }

    /// Places along the lane of a line, from the end where its label is now to the other one.
    private func places(for label: LaidOutBoard.Label, alongLaneOf curve: EdgeCurve) -> [LaidOutBoard.Label] {
        let ends = [curve.start, curve.end].map { axis == .right ? $0.x : $0.y }
        let (first, length) = (axis == .right ? label.frame.minX : label.frame.minY, axis.main(label.frame.size))
        let (low, high) = (min(ends[0], ends[1]) + Self.corner, max(ends[0], ends[1]) - Self.corner - length)
        let steps = high > low ? stride(from: low, through: high, by: Self.labelStep).sorted { abs($0 - first) < abs($1 - first) } : []
        return ([first] + steps).map { main in
            LaidOutBoard.Label(text: label.text, frame: CGRect(
                origin: axis == .right ? CGPoint(x: main, y: label.frame.minY) : CGPoint(x: label.frame.minX, y: main), size: label.frame.size
            ))
        }
    }
}
