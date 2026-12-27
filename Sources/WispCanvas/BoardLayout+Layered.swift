import CoreGraphics

extension BoardLayout {
    /// Below this, text is hard to read and it is worth turning the flow the other way.
    private static let readableScale: CGFloat = 0.74
    /// Columns that run back up read badly, so a flow that runs down folds only when it would be this small.
    private static let columnFoldScale: CGFloat = 0.55
    /// Turning moves every node, so it has to pay.
    private static let turnGain: CGFloat = 1.15
    private static let partGap: CGFloat = 40

    /// Flows run along the longer side of the area and trees run down. A flow that is too long folds into rows, and
    /// one that would still be too small to read is turned the other way.
    static func layeredDrawing(of board: Board, isTree: Bool, area: CGSize, measure: Measure) -> Drawing {
        let parts = parts(of: board, isTree: isTree, measure: measure)
        let axis: FlowAxis = isTree || area.height > area.width ? .down : .right
        let solved = parts.map { flow(of: $0, order: nil, axis: axis) }
        let drawing = drawing(of: solved.map(\.flow), axis: axis, area: area)
        let scale = exactScale(of: drawing.bounds.size, area)
        guard scale < readableScale else { return drawing.inOrder(of: board) }
        // The order within layers is the slow part, and it is the same both ways.
        let other: FlowAxis = axis == .right ? .down : .right
        let flows = zip(parts, solved).map { flow(of: $0, order: $1.order, axis: other).flow }
        let turned = self.drawing(of: flows, axis: other, area: area)
        let isWorthIt = exactScale(of: turned.bounds.size, area) > scale * turnGain
        return (isWorthIt ? turned : drawing).inOrder(of: board)
    }

    private static func drawing(of flows: [FoldableFlow], axis: FlowAxis, area: CGSize) -> Drawing {
        let flat = packed(flows.map(\.flat), axis: axis, area: area)
        let scale = exactScale(of: flat.bounds.size, area)
        guard scale < (axis == .right ? 1 : columnFoldScale), flows.contains(where: \.canFold) else { return flat }
        // The first size at which the rows fit is the largest.
        for size in stride(from: CGFloat(1), to: scale, by: -0.06) {
            let rows = flows.map { $0.folded(limit: axis.main(area) / size, breadth: axis.cross(area) / size) }
            guard !rows.contains(where: { $0 == nil }) else { continue }
            let folded = packed(rows.compactMap { $0 }, axis: axis, area: area)
            if exactScale(of: folded.bounds.size, area) >= size - 0.001 { return folded }
        }
        return flat
    }

    private static func flow(of part: FlowPart, order: [[Int]]?, axis: FlowAxis) -> (flow: FoldableFlow, order: [[Int]]) {
        let graph = LayerGraph(part: part, axis: axis)
        let order = order ?? LayerOrder.best(for: graph)
        let places = CrossPositions(graph: graph, order: order).solved()
        guard !part.groups.isEmpty else {
            return (FoldableFlow(router: FlowRouter(graph: graph, places: places, spans: [])), order)
        }
        let room = GroupRoom(graph: graph, order: order, places: places).solved()
        return (FoldableFlow(router: FlowRouter(graph: graph, places: room.places, spans: room.spans)), order)
    }

    /// Puts parts side by side across the flow. Rows with several parts are used only when that makes everything bigger.
    private static func packed(_ blocks: [Drawing], axis: FlowAxis, area: CGSize) -> Drawing {
        guard blocks.count > 1 else { return blocks.first ?? Drawing() }
        let limits = [0] + [1, 0.85, 0.7, 0.55, 0.4, 0.3, 0.2].map { axis.main(area) / $0 }
        var best = shelves(blocks, axis: axis, limit: 0)
        var scale = exactScale(of: best.size, area)
        for limit in limits.dropFirst() where scale < 1 {
            let candidate = shelves(blocks, axis: axis, limit: limit)
            let candidateScale = exactScale(of: candidate.size, area)
            if candidateScale > scale * 1.05 { (best, scale) = (candidate, candidateScale) }
        }
        let placed = zip(blocks, best.origins).map { block, origin in
            block.placed(by: Placement(scale: 1, x: origin.x - block.bounds.minX, y: origin.y - block.bounds.minY))
        }
        // The first node of the board stays in the middle while there is room.
        let root = placed[0].nodes.first?.frame.center ?? .zero
        return Drawing(
            nodes: placed.flatMap(\.nodes), edges: placed.flatMap(\.edges), groups: placed.flatMap(\.groups),
            pinX: axis == .right ? .start : .at(root.x), pinY: axis == .right ? .at(root.y) : .start
        )
    }

    private static func exactScale(of size: CGSize, _ area: CGSize) -> CGFloat {
        min(1, area.width / max(size.width, 1), area.height / max(size.height, 1))
    }

    /// Fills rows along the flow up to `limit`, each with at least one part.
    private static func shelves(_ blocks: [Drawing], axis: FlowAxis, limit: CGFloat) -> (origins: [CGPoint], size: CGSize) {
        var origins: [CGPoint] = []
        var (main, cross, depth, longest) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        for block in blocks {
            let (length, breadth) = (axis.main(block.bounds.size), axis.cross(block.bounds.size))
            if main > 0, main + length > limit { (main, cross, depth) = (0, cross + depth + partGap, 0) }
            origins.append(axis.point(main, cross))
            longest = max(longest, main + length)
            main += length + partGap * 1.5
            depth = max(depth, breadth)
        }
        let size = axis.point(longest, cross + depth)
        return (origins, CGSize(width: size.x, height: size.y))
    }
}

private extension Drawing {
    /// Nodes, lines and groups in the order they arrived, not part by part.
    func inOrder(of board: Board) -> Drawing {
        func sorted<Item, ID: Hashable>(_ items: [Item], _ id: (Item) -> ID, by order: [ID]) -> [Item] {
            let found = Dictionary(items.map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
            return order.compactMap { found[$0] }
        }
        return Drawing(
            nodes: sorted(nodes, \.id, by: board.nodes.map(\.id)), edges: sorted(edges, \.id, by: board.edges.map(\.id)),
            groups: sorted(groups, \.id, by: board.groups.map(\.id)), pinX: pinX, pinY: pinY
        )
    }
}
