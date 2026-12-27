import CoreGraphics

/// Where each line meets the side of a node. Every line has a place of its own, so no two run over the same path.
///
/// A line that can run straight keeps the place that makes it straight, and the others go beside it in the order of
/// where they lead, so that they do not cross on their way out.
struct PortOffsets {
    private static let spacing: CGFloat = 13
    /// A neighbor this close to being in line gets a straight line.
    private static let snap: CGFloat = 12
    private static let straightWeight: CGFloat = 1e7

    private struct End {
        let link: Int
        /// Where the line would like to meet the side, from its middle.
        let wish: CGFloat?
        /// What the line leads to, across the flow.
        let place: CGFloat
        let isAgainstFlow: Bool
    }

    /// Offsets from the middle of the side, at the earlier and at the later end of each link.
    private let low: [CGFloat]
    private let high: [CGFloat]

    init(graph: LayerGraph, places: [CGFloat]) {
        var sides = [[End]](repeating: [], count: graph.part.nodes.count * 2)
        for (link, chain) in graph.chains.enumerated() where graph.part.links[link].isDrawn {
            guard graph.turnSide(ofLink: link, places: places) == nil else { continue }
            let last = chain.count - 1
            for (node, next, side) in [(chain[0], chain[1], 1), (chain[last], chain[last - 1], 0)] {
                let distance = places[next] - places[node]
                // Two nodes that face each other meet halfway.
                let wish = abs(distance) <= Self.snap ? (graph.items[next].role == .node ? distance / 2 : distance) : nil
                sides[node * 2 + side].append(End(link: link, wish: wish, place: places[next], isAgainstFlow: graph.isReversed[link]))
            }
        }
        var (low, high) = ([CGFloat](repeating: 0, count: graph.chains.count), [CGFloat](repeating: 0, count: graph.chains.count))
        for (side, ends) in sides.enumerated() where !ends.isEmpty {
            let node = graph.part.nodes[side / 2]
            let reach = node.shape.portReach(across: graph.axis.cross(node.size) / 2)
            for (end, offset) in Self.placed(ends, reach: reach) {
                if side % 2 == 1 { low[end] = offset } else { high[end] = offset }
            }
        }
        self.low = low
        self.high = high
    }

    func offset(ofLink link: Int, isLower: Bool) -> CGFloat { isLower ? low[link] : high[link] }

    private static func placed(_ ends: [End], reach: CGFloat) -> [(link: Int, offset: CGFloat)] {
        let sorted = ends.sorted { ($0.place, $0.isAgainstFlow ? 1 : 0, $0.link) < ($1.place, $1.isAgainstFlow ? 1 : 0, $1.link) }
        // Only one line can have the straight way.
        let straight = sorted.indices.filter { sorted[$0].wish != nil }.min {
            (sorted[$0].isAgainstFlow ? 1 : 0, abs(sorted[$0].wish ?? 0)) < (sorted[$1].isAgainstFlow ? 1 : 0, abs(sorted[$1].wish ?? 0))
        }
        let longest = straight.map { max($0, sorted.count - 1 - $0) } ?? (sorted.count - 1)
        let room = straight.map { reach - abs(sorted[$0].wish ?? 0) } ?? reach * 2
        let gap = longest == 0 ? 0 : min(spacing, max(room, 0) / CGFloat(longest))
        let goals = sorted.indices.map { index in
            Goal(place: index == straight ? max(-reach, min(reach, sorted[index].wish ?? 0)) : 0, weight: index == straight ? straightWeight : 1)
        }
        let places = Goal.nearest(goals, gaps: [CGFloat](repeating: gap, count: sorted.count - 1))
        return zip(sorted, places).map { ($0.link, $1) }
    }
}

private extension NodeShape {
    /// How far from the middle of a side a line may still meet it, clear of the round corners.
    func portReach(across: CGFloat) -> CGFloat {
        switch self {
        case .diamond: return across * 0.52
        case let .rounded(radius): return max(across - min(radius, across) * 0.55, across * 0.4)
        }
    }
}

extension LayerGraph {
    /// Air between a node and a lane that runs past it.
    static let laneClearance: CGFloat = 18

    /// The side on which a line that runs back can go around the nodes in between: it leaves its node across the flow,
    /// passes everything on a lane of its own and comes back in. That keeps it apart from the lines of the flow.
    /// 1 is after the nodes across the flow and -1 before them. Nil when something is in the way.
    func turnSide(ofLink link: Int, places: [CGFloat]) -> CGFloat? {
        let chain = chains[link]
        guard isReversed[link], chain.count > 2, part.links[link].isDrawn else { return nil }
        let (first, last) = (chain[0], chain[chain.count - 1])
        guard part.loops[first] == nil, part.loops[last] == nil else { return nil }
        let lane = places[chain[1]]
        guard chain.dropFirst().dropLast().allSatisfy({ abs(places[$0] - lane) < 0.5 }) else { return nil }
        for side in [1, -1] as [CGFloat] {
            let isOpen = [first, last].allSatisfy { node in
                let border = places[node] + side * (side > 0 ? items[node].after : items[node].before)
                guard (lane - border) * side >= Self.laneClearance - 0.5 else { return false }
                return layers[items[node].layer].allSatisfy { other in
                    other == node || (places[other] - places[node]) * side <= 0 || (places[other] - lane) * side > 0
                }
            }
            if isOpen { return side }
        }
        return nil
    }
}
