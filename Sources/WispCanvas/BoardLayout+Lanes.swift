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
    /// How far beside each other two lines are when they use the same side of a node.
    private static let step: CGFloat = 14
    /// A row that starts nearly under the end of the last one is joined by a straight line. This is a part of the node.
    private static let nearlyUnder: CGFloat = 0.3

    let lanes: [Lane]
    /// How far apart the rows have to be.
    let room: CGFloat

    /// `main` is the middle of a node along the flow, in its own row.
    init(of fold: FoldableFlow.Fold, in graph: LayerGraph, main: (Int) -> CGFloat) {
        let links = Self.links(of: fold, in: graph)
        let ends = links.map { Self.ends(of: $0, among: links, fold: fold, graph: graph, main: main) }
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
        func offset(_ links: [Int]) -> CGFloat {
            (CGFloat(links.firstIndex(of: link) ?? 0) - CGFloat(links.count - 1) / 2) * step
        }
        let (start, end) = (main(from) + offset(starts), main(to) + offset(ends))
        let isAlone = link == fold.link && starts.count == 1 && ends.count == 1
        let isStraight = isAlone && abs(end - start) <= graph.axis.main(graph.part.nodes[from].size) * nearlyUnder
        return (isStraight ? end : start, end)
    }
}
