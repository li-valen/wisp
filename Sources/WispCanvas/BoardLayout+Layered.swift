import CoreGraphics

extension BoardLayout {
    /// The smallest scale at which all text can still be read at arm's length on a small laptop, about 13 points for the
    /// smallest type. A layout breaks lines sooner, folds or turns before it goes below this. See `CanvasTheme.smallestType`.
    public static let readableScale: CGFloat = 0.9
    /// Turning moves every node, so it has to pay.
    private static let turnGain: CGFloat = 1.08
    private static let sizeStep: CGFloat = 0.05
    private static let partGap: CGFloat = 40

    /// Flows run along the longer side of the area and trees run down. One that is too long folds into rows, then breaks
    /// its text into narrower nodes, and is turned the other way last.
    static func layeredDrawing(of board: Board, isTree: Bool, area: CGSize, measure: Measure) -> Drawing {
        let axis: FlowAxis = isTree || area.height > area.width ? .down : .right
        let parts = parts(of: board, isTree: isTree, measure: measure)
        let solved = parts.map { flow(of: $0, order: nil, axis: axis) }
        // The order within layers is the slow part, and it is the same for every shape of the nodes and both ways.
        func attempt(_ parts: [FlowPart], _ axis: FlowAxis) -> (drawing: Drawing, scale: CGFloat) {
            let flows = zip(parts, solved).map { flow(of: $0, order: $1.order, axis: axis).flow }
            return scaled(drawing(of: flows, axis: axis, area: area), in: area)
        }
        let first = scaled(drawing(of: solved.map(\.flow), axis: axis, area: area), in: area)
        guard first.scale < readableScale else { return first.drawing.inOrder(of: board) }
        let compactParts = self.parts(of: board, isTree: isTree, isCompact: true, measure: measure)
        let compact = attempt(compactParts, axis)
        let upright = compact.scale > first.scale ? compact : first
        guard upright.scale < readableScale else { return upright.drawing.inOrder(of: board) }
        let turned = attempt(compactParts, axis == .right ? .down : .right)
        return (turned.scale > upright.scale * turnGain ? turned : upright).drawing.inOrder(of: board)
    }

    private static func scaled(_ drawing: Drawing, in area: CGSize) -> (drawing: Drawing, scale: CGFloat) {
        (drawing, exactScale(of: drawing.bounds.size, area))
    }

    private static func drawing(of flows: [FoldableFlow], axis: FlowAxis, area: CGSize) -> Drawing {
        let flat = packed(flows.map(\.flat), axis: axis, area: area)
        let scale = exactScale(of: flat.bounds.size, area)
        guard scale < 1, flows.contains(where: \.canFold) else { return flat }
        // The first size at which the rows fit is the largest.
        for size in stride(from: CGFloat(1), to: scale, by: -sizeStep) {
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
        let expected = edges.filter(\.isExpected)
        return Drawing(
            nodes: sorted(nodes, \.id, by: board.nodes.map(\.id)), edges: sorted(edges, \.id, by: board.edges.map(\.id)) + expected,
            groups: sorted(groups, \.id, by: board.groups.map(\.id)), pinX: pinX, pinY: pinY
        )
    }
}
