import CoreGraphics

/// The lanes in the gap between two rows, one for each line that leads from the upper row into the lower one.
struct BridgeLanes {
    struct Lane {
        let link: Int
        /// Where along the flow the line leaves its first node, and where it meets its last one.
        let start: CGFloat
        let end: CGFloat
        /// How far the lane is from the start of the gap.
        let depth: CGFloat

        /// Whether a line that passes this lane at a place along the flow crosses it.
        func isCrossed(at main: CGFloat) -> Bool { main > min(start, end) && main < max(start, end) }
    }

    /// From one lane to the next.
    private static let width: CGFloat = 20
    /// The same where a line crosses the next lane. It holds a bend of 13 points, 12 of straight line, half of the gap at the
    /// crossing, and air, so that the line can be followed across.
    private static let crossedWidth: CGFloat = 36
    private static let air: CGFloat = 10
    /// Room for an arrowhead and the bend before it.
    private static let approach: CGFloat = 23
    /// How far beside each other two lines are when they use the same side of a node, and how much of the side they may use.
    private static let step: CGFloat = 14
    private static let usedSide: CGFloat = 0.75
    /// A row that starts nearly under the end of the last one is joined by a straight line. This is a part of the node.
    private static let nearlyUnder: CGFloat = 0.3
    /// How far a line that comes down past the start of another one stays from it: on the side to which that one turns, where
    /// it has to clear the bend, and on the other.
    private static let besideBend: CGFloat = 14
    private static let besideLine: CGFloat = 12

    let lanes: [Lane]
    /// How far apart the rows have to be.
    let room: CGFloat

    /// `main` is the middle of a node along the flow, in its own row.
    init(of fold: FoldableFlow.Fold, in graph: LayerGraph, main: (Int) -> CGFloat) {
        let links = Self.links(of: fold, in: graph)
        let ends = Self.parted(
            links.map { Self.ends(of: $0, among: links, fold: fold, graph: graph, main: main) },
            nodes: links.map { link in
                let last = graph.chains[link][graph.chains[link].count - 1]
                return (main(last), graph.axis.main(graph.part.nodes[last].size) / 2)
            }
        )
        let labels = links.map { link in
            graph.part.links[link].label.map { graph.axis.cross($0.size) + LayerGraph.labelGap } ?? 0
        }
        // A label is above its line when the flow runs right, and after it when it runs down.
        let isLabelFirst = graph.axis == .right
        lanes = links.indices.reduce(into: []) { lanes, index in
            let (link, start, end) = (links[index], ends[index].start, ends[index].end)
            guard let last = lanes.last else {
                let depth = Self.air + Self.width / 2 + (isLabelFirst ? labels[index] : 0)
                return lanes.append(Lane(link: link, start: start, end: end, depth: depth))
            }
            let lane = Lane(link: link, start: start, end: end, depth: 0)
            let least = lane.isCrossed(at: last.end) || last.isCrossed(at: start) ? Self.crossedWidth : 0
            let depth = last.depth + max(least, Self.width + labels[isLabelFirst ? index : index - 1])
            lanes.append(Lane(link: link, start: start, end: end, depth: depth))
        }
        room = (lanes.last?.depth ?? 0) + (isLabelFirst ? 0 : labels.last ?? 0) + Self.width / 2 + Self.approach
    }

    func lane(of link: Int) -> Lane? { lanes.first { $0.link == link } }

    /// From the first lane to the last. The line back to the start of the row comes before lines that leave the same node and
    /// after all others, which is how they cross least.
    private static func links(of fold: FoldableFlow.Fold, in graph: LayerGraph) -> [Int] {
        let drawn = fold.bridges.filter { graph.part.links[$0].isDrawn }
        let after = drawn.filter { graph.chains[$0][0] == fold.from }
        return drawn.filter { !after.contains($0) } + [fold.link] + after
    }

    /// Lines that share a side of a node stand next to each other on it.
    private static func ends(
        of link: Int, among links: [Int], fold: FoldableFlow.Fold, graph: LayerGraph, main: (Int) -> CGFloat
    ) -> (start: CGFloat, end: CGFloat) {
        func last(_ link: Int) -> Int { graph.chains[link][graph.chains[link].count - 1] }
        let (from, to) = (graph.chains[link][0], last(link))
        let (starts, ends) = (links.filter { graph.chains[$0][0] == from }, links.filter { last($0) == to })
        func offset(_ links: [Int], on node: Int) -> CGFloat {
            let room = graph.axis.main(graph.part.nodes[node].size) * usedSide / CGFloat(max(links.count - 1, 1))
            return (CGFloat(links.firstIndex(of: link) ?? 0) - CGFloat(links.count - 1) / 2) * min(step, room)
        }
        let (start, end) = (main(from) + offset(starts, on: from), main(to) + offset(ends, on: to))
        let isAlone = link == fold.link && starts.count == 1 && ends.count == 1
        let isStraight = isAlone && abs(end - start) <= graph.axis.main(graph.part.nodes[from].size) * nearlyUnder
        return (isStraight ? end : start, end)
    }

    /// Moves the end of a line to the side when it would come down right where a line of a later lane starts, since the two
    /// would run over each other there. `nodes` has the middle and half the length of the node at each end.
    private static func parted(
        _ ends: [(start: CGFloat, end: CGFloat)], nodes: [(middle: CGFloat, half: CGFloat)]
    ) -> [(start: CGFloat, end: CGFloat)] {
        ends.indices.map { index in
            let own = ends[index]
            let blocker = ends[(index + 1)...].first { other in
                let past = (own.end - other.start) * side(of: other)
                return past > -besideBend && past < besideLine
            }
            guard let blocker else { return own }
            let options = [-besideBend, besideLine].map { blocker.start + $0 * side(of: blocker) }.sorted { abs($0 - own.end) < abs($1 - own.end) }
            let free = options.first { option in
                let isOnNode = abs(option - nodes[index].middle) <= nodes[index].half * 0.8
                return isOnNode && !ends.indices.contains { $0 != index && abs(ends[$0].end - option) < besideLine - 2 }
            }
            return (own.start, free ?? own.end)
        }
    }

    /// 1 when a line turns back toward the start of the row, and -1 when it turns ahead.
    private static func side(of line: (start: CGFloat, end: CGFloat)) -> CGFloat { line.end < line.start ? 1 : -1 }
}
