import CoreGraphics

/// A laid out part that can be folded into rows, the way text wraps, so that a long chain keeps its size.
///
/// Rows run back and forth. A fold is made only where a single line leads from a node that is alone in its layer to
/// another one that is, so the line between two rows is short, straight and clear of everything.
struct FoldableFlow {
    private struct Fold {
        /// The last layer of one row and the first of the next.
        let end: Int
        let start: Int
        let from: Int
        let to: Int
        let link: Int
    }

    private struct Row {
        let layers: ClosedRange<Int>
        /// 1 along the flow, -1 back.
        let direction: CGFloat
        /// The place along the unfolded flow that goes to `target`.
        let origin: CGFloat
        let target: CGFloat
        let shift: CGFloat

        func main(_ value: CGFloat) -> CGFloat { target + direction * (value - origin) }
    }

    private static let rowGap: CGFloat = 46

    let flat: Drawing
    private let graph: LayerGraph
    private let lines: [(edge: LaidOutBoard.Edge, layer: Int, link: Int?)]
    private let folds: [Fold]

    init(router: FlowRouter) {
        graph = router.graph
        lines = router.lines
        flat = router.drawing(lines: lines.map(\.edge))
        folds = Self.folds(of: router.graph)
    }

    var canFold: Bool { !folds.isEmpty }

    private static func folds(of graph: LayerGraph) -> [Fold] {
        guard graph.part.groups.isEmpty else { return [] }
        let nodeLayers = graph.layers.indices.filter { !graph.isLabelLayer[$0] }
        return zip(nodeLayers, nodeLayers.dropFirst()).compactMap { end, start in
            guard graph.layers[end].count == 1, graph.layers[start].count == 1 else { return nil }
            let (from, to) = (graph.layers[end][0], graph.layers[start][0])
            let joining = graph.chains.indices.filter { graph.chains[$0].first == from && graph.chains[$0].last == to }
            guard joining.count == 1, !graph.isReversed[joining[0]], graph.part.loops[from] == nil else { return nil }
            return Fold(end: end, start: start, from: from, to: to, link: joining[0])
        }
    }

    /// Rows no longer than `limit`, as far as the folds allow.
    func folded(limit: CGFloat) -> Drawing {
        let rows = rows(limit: limit)
        guard rows.count > 1 else { return flat }
        let rowOfLayer = rows.enumerated().reduce(into: [Int](repeating: 0, count: graph.layers.count)) { result, row in
            for layer in row.element.layers { result[layer] = row.offset }
        }
        let nodes = flat.nodes.indices.map { index -> LaidOutBoard.Node in
            let row = rows[rowOfLayer[graph.items[index].layer]]
            return graph.part.nodes[index].placed(at: moved(flat.nodes[index].frame.center, row))
        }
        let used = Dictionary(uniqueKeysWithValues: folds.filter { rowOfLayer[$0.end] != rowOfLayer[$0.start] }.map { ($0.link, $0) })
        let edges = lines.map { line -> LaidOutBoard.Edge in
            if let link = line.link, let fold = used[link] { return connector(fold, line.edge, nodes) }
            return moved(line.edge, rows[rowOfLayer[line.layer]])
        }
        let root = nodes[0].frame.center
        return Drawing(
            nodes: nodes, edges: edges, pinX: graph.axis == .right ? .start : .at(root.x), pinY: graph.axis == .right ? .at(root.y) : .start
        )
    }

    // MARK: Rows

    /// Fills each row before it starts the next, so nodes that have a place keep it when more arrive.
    private func rows(limit: CGFloat) -> [Row] {
        let spans = graph.layers.map { layer in layer.filter { $0 < flat.nodes.count }.map { mainSpan(flat.nodes[$0].frame) } }
        let ends = folds.map { fold in (low: spans[fold.end][0], high: spans[fold.start][0]) }
        let last = graph.layers.count - 1
        let first = spans[0].map(\.lowerBound).min() ?? 0
        var rows = [Row(layers: 0 ... last, direction: 1, origin: first, target: 0, shift: 0)]
        while let row = rows.last {
            let farEnd = spans[last].map { row.main($0.upperBound) }
            if farEnd.allSatisfy({ (0 ... limit).contains($0) }) { break }
            let open = folds.indices.filter { folds[$0].end >= row.layers.lowerBound }
            let fitting = open.filter { index in
                let (low, high) = ends[index]
                let turn = row.main(middle(low))
                let reach = max(low.upperBound - low.lowerBound, high.upperBound - high.lowerBound) / 2
                return turn - reach >= -0.01 && turn + reach <= limit + 0.01
            }
            guard let next = fitting.last ?? open.first else { break }
            let fold = folds[next]
            let done = Row(
                layers: row.layers.lowerBound ... fold.start - 1, direction: row.direction, origin: row.origin, target: row.target, shift: row.shift
            )
            rows[rows.count - 1] = done
            rows.append(Row(
                layers: fold.start ... last, direction: -row.direction, origin: middle(ends[next].high),
                target: row.main(middle(ends[next].low)), shift: 0
            ))
        }
        return stacked(rows)
    }

    /// Moves each row past the one before it, with room for the label of the line that joins them.
    private func stacked(_ rows: [Row]) -> [Row] {
        var end: CGFloat = 0
        return rows.enumerated().map { index, row in
            let boxes = flat.nodes.indices.filter { row.layers.contains(graph.items[$0].layer) }.map { flat.nodes[$0].frame }
                + lines.filter { row.layers.contains($0.layer) && !isJoint($0.link, after: row) }
                .flatMap { [$0.edge.curve.bounds] + ($0.edge.label.map { [$0.frame] } ?? []) }
            let spans = boxes.map(crossSpan)
            let (low, high) = (spans.map(\.lowerBound).min() ?? 0, spans.map(\.upperBound).max() ?? 0)
            let label = folds.first { $0.start == row.layers.lowerBound }.flatMap { graph.part.links[$0.link].label }
            let gap = index == 0 ? 0 : Self.rowGap + (label.map { max(0, graph.axis.cross($0.size) - 10) } ?? 0)
            let shift = end + gap - low
            end = shift + high
            return Row(layers: row.layers, direction: row.direction, origin: row.origin, target: row.target, shift: shift)
        }
    }

    /// Whether a line leads from this row to the next.
    private func isJoint(_ link: Int?, after row: Row) -> Bool {
        folds.contains { $0.link == link && row.layers.contains($0.end) && !row.layers.contains($0.start) }
    }

    private func middle(_ span: ClosedRange<CGFloat>) -> CGFloat { (span.lowerBound + span.upperBound) / 2 }

    private func mainSpan(_ frame: CGRect) -> ClosedRange<CGFloat> {
        graph.axis == .right ? frame.minX ... frame.maxX : frame.minY ... frame.maxY
    }

    private func crossSpan(_ frame: CGRect) -> ClosedRange<CGFloat> {
        graph.axis == .right ? frame.minY ... frame.maxY : frame.minX ... frame.maxX
    }

    // MARK: Moving

    private func moved(_ point: CGPoint, _ row: Row) -> CGPoint {
        let (main, cross) = graph.axis == .right ? (point.x, point.y) : (point.y, point.x)
        return graph.axis.point(row.main(main), cross + row.shift)
    }

    private func moved(_ edge: LaidOutBoard.Edge, _ row: Row) -> LaidOutBoard.Edge {
        let curve = EdgeCurve(start: moved(edge.curve.start, row), segments: edge.curve.segments.map {
            .init(control1: moved($0.control1, row), control2: moved($0.control2, row), end: moved($0.end, row))
        })
        let label = edge.label.map { label in
            LaidOutBoard.Label(text: label.text, frame: CGRect(center: moved(label.frame.center, row), size: label.frame.size))
        }
        return .init(id: edge.id, curve: curve, label: label)
    }

    /// The line from the end of one row to the start of the next, with its label halfway.
    private func connector(_ fold: Fold, _ edge: LaidOutBoard.Edge, _ nodes: [LaidOutBoard.Node]) -> LaidOutBoard.Edge {
        let (from, to, axis) = (nodes[fold.from].frame, nodes[fold.to].frame, graph.axis)
        let start = axis == .right ? CGPoint(x: from.midX, y: from.maxY) : CGPoint(x: from.maxX, y: from.midY)
        let end = axis == .right ? CGPoint(x: from.midX, y: to.minY) : CGPoint(x: to.minX, y: from.midY)
        let label = graph.part.links[fold.link].label.map { label -> LaidOutBoard.Label in
            let middle = start.moved(toward: end, by: 0.45)
            return axis == .right
                ? label.label(at: CGPoint(x: middle.x + LayerGraph.labelGap + 2, y: middle.y - label.size.height / 2))
                : label.label(at: CGPoint(x: middle.x - label.size.width / 2, y: middle.y - LayerGraph.labelGap - label.size.height))
        }
        return .init(id: edge.id, curve: EdgeCurve(start: start, segments: [.line(from: start, to: end)]), label: label)
    }
}
