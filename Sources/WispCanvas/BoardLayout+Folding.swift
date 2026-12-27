import CoreGraphics

/// A laid out part that can be folded into rows, the way text wraps, so that a long chain keeps its size.
///
/// Rows run back and forth. A fold is made only where a single line leads from a node that is alone in its layer to
/// another one that is, so the line between two rows is short, straight and clear of everything. Lines that skip ahead
/// past the fold become bridges: they leave through the bottom of their node and run between the two rows.
struct FoldableFlow {
    struct Fold {
        /// The last layer of one row and the first of the next.
        let end: Int
        let start: Int
        let from: Int
        let to: Int
        let link: Int
        /// Other links that cross it.
        let bridges: [Int]
    }

    /// A line that a fold may cut, with the layers it spans and what it covers across the flow.
    private struct LooseLine {
        let layers: ClosedRange<Int>
        let span: ClosedRange<CGFloat>
    }

    private struct Row {
        let layers: ClosedRange<Int>
        /// 1 along the flow, -1 back.
        let direction: CGFloat
        /// The place along the unfolded flow that goes to `target`.
        let origin: CGFloat
        let target: CGFloat
        let shift: CGFloat
        /// Where the gap before this row starts, across the flow.
        var gapStart: CGFloat = 0

        func main(_ value: CGFloat) -> CGFloat { target + direction * (value - origin) }
    }

    private static let rowGap: CGFloat = 46

    let flat: Drawing
    let graph: LayerGraph
    private let lines: [(edge: LaidOutBoard.Edge, layer: Int, link: Int?)]
    private let folds: [Fold]
    /// What the nodes and lines that start in each layer cover across the flow, apart from lines that may be cut.
    private let extents: [ClosedRange<CGFloat>?]
    private let looseLines: [LooseLine]

    init(router: FlowRouter) {
        let (graph, lines) = (router.graph, router.lines)
        let flat = router.drawing(lines: lines.map(\.edge))
        let folds = graph.folds(places: router.places)
        self.graph = graph
        self.lines = lines
        self.flat = flat
        self.folds = folds
        let cut = Set(folds.flatMap { [$0.link] + $0.bridges })
        func isCut(_ link: Int?) -> Bool { link.map(cut.contains) ?? false }
        func boxes(_ edge: LaidOutBoard.Edge) -> [CGRect] { [edge.curve.bounds] + (edge.label.map { [$0.frame] } ?? []) }
        let fixed = folds.isEmpty ? [] : lines.filter { !isCut($0.link) }
        let nodes = flat.nodes.indices.map { (layer: graph.items[$0].layer, box: flat.nodes[$0].frame) }
        extents = Self.extents(of: nodes + fixed.flatMap { line in boxes(line.edge).map { (line.layer, $0) } }, graph)
        looseLines = lines.filter { isCut($0.link) }.flatMap { line in
            boxes(line.edge).map { LooseLine(layers: graph.layers(ofLink: line.link ?? 0), span: Self.crossSpan($0, graph.axis)) }
        }
    }

    private static func crossSpan(_ box: CGRect, _ axis: FlowAxis) -> ClosedRange<CGFloat> {
        axis == .right ? box.minY ... box.maxY : box.minX ... box.maxX
    }

    private static func extents(of boxes: [(layer: Int, box: CGRect)], _ graph: LayerGraph) -> [ClosedRange<CGFloat>?] {
        boxes.reduce(into: [ClosedRange<CGFloat>?](repeating: nil, count: graph.layers.count)) { result, item in
            let span = crossSpan(item.box, graph.axis)
            result[item.layer] = result[item.layer].map { $0.union(span) } ?? span
        }
    }

    var canFold: Bool { !folds.isEmpty }

    /// Rows no longer than `limit`, or nil when they would reach further than `breadth` across the flow.
    func folded(limit: CGFloat, breadth: CGFloat) -> Drawing? {
        let rows = rows(limit: limit)
        guard let last = rows.last, last.shift + extent(of: last).upperBound <= breadth + 0.01 else { return nil }
        guard rows.count > 1 else { return flat }
        let rowOfLayer = rows.enumerated().reduce(into: [Int](repeating: 0, count: graph.layers.count)) { result, row in
            for layer in row.element.layers { result[layer] = row.offset }
        }
        let nodes = flat.nodes.indices.map { index -> LaidOutBoard.Node in
            let row = rows[rowOfLayer[graph.items[index].layer]]
            return graph.part.nodes[index].placed(at: moved(flat.nodes[index].frame.center, row))
        }
        let used = folds.filter { rowOfLayer[$0.end] != rowOfLayer[$0.start] }
        let edges = lines.map { line -> LaidOutBoard.Edge in
            if let fold = used.first(where: { $0.link == line.link }) {
                return connector(fold, line.edge, nodes, direction: rows[rowOfLayer[fold.end]].direction)
            }
            guard let link = line.link, let fold = used.first(where: { $0.bridges.contains(link) }) else {
                return moved(line.edge, rows[rowOfLayer[line.layer]])
            }
            return Bridge(graph: graph, fold: fold, nodes: nodes, gapStart: rows[rowOfLayer[fold.start]].gapStart).edge(link, id: line.edge.id)
        }
        guard let clear = clearLabels(edges, used: used, nodes: nodes) else { return nil }
        let root = nodes[0].frame.center
        return Drawing(
            nodes: nodes, edges: clear, pinX: graph.axis == .right ? .start : .at(root.x), pinY: graph.axis == .right ? .at(root.y) : .start
        )
    }

    /// Finds a free place for the labels of all lines between rows. Nil when there is none.
    private func clearLabels(_ edges: [LaidOutBoard.Edge], used: [Fold], nodes: [LaidOutBoard.Node]) -> [LaidOutBoard.Edge]? {
        guard used.contains(where: { !$0.bridges.isEmpty }) else { return edges }
        let traces = edges.map { $0.curve.points(perSegment: 16) }
        return edges.indices.reduce(edges) { result, index -> [LaidOutBoard.Edge]? in
            guard let result, let link = lines[index].link, let label = result[index].label else { return result }
            let isBridge = used.contains { $0.bridges.contains(link) }
            guard isBridge || used.contains(where: { $0.link == link }) else { return result }
            let options = isBridge ? Bridge.places(for: label, along: result[index].curve, axis: graph.axis) : [label]
            let others = result.indices.filter { $0 != index }.compactMap { result[$0].label?.frame } + nodes.map(\.frame)
            let free = options.first { option in
                let room = option.frame.insetBy(dx: -2, dy: -2)
                return !others.contains(where: room.intersects) && !traces.contains { zip($0, $0.dropFirst()).contains { room.isTouched(from: $0, to: $1) } }
            }
            guard let free else { return nil }
            let edge = LaidOutBoard.Edge(id: result[index].id, curve: result[index].curve, label: free)
            return Array(result[..<index]) + [edge] + Array(result[(index + 1)...])
        }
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
            // A bridge reaches from one row into the next, and no further.
            let open = folds.indices.filter { index in
                folds[index].end >= row.layers.lowerBound
                    && folds[index].bridges.allSatisfy { graph.layers(ofLink: $0).lowerBound >= row.layers.lowerBound }
            }
            let fitting = open.filter { index in
                let (low, high) = ends[index]
                let turn = row.main(middle(low))
                let reach = max(low.upperBound - low.lowerBound, high.upperBound - high.lowerBound) / 2
                return turn - reach >= -0.01 && turn + reach <= limit + 0.01
            }
            guard let next = fitting.last ?? open.first else { break }
            let fold = folds[next]
            let done = Row(
                layers: row.layers.lowerBound ... fold.start - 1, direction: row.direction, origin: row.origin, target: row.target,
                shift: row.shift
            )
            rows[rows.count - 1] = done
            rows.append(Row(
                layers: fold.start ... last, direction: -row.direction, origin: middle(ends[next].high),
                target: row.main(middle(ends[next].low)), shift: 0
            ))
        }
        return stacked(rows)
    }

    /// Moves each row past the one before it, with room for the lines between them and their labels.
    private func stacked(_ rows: [Row]) -> [Row] {
        var end: CGFloat = 0
        return rows.enumerated().map { index, row in
            let extent = extent(of: row)
            let fold = folds.first { $0.start == row.layers.lowerBound }
            let label = fold.flatMap { graph.part.links[$0.link].label }
            let joint = Self.rowGap + (label.map { max(0, graph.axis.cross($0.size) - 10) } ?? 0)
            let gap = index == 0 ? 0 : max(joint, fold.map { Bridge.room(for: $0, in: graph) } ?? 0)
            let (gapStart, shift) = (end, end + gap - extent.lowerBound)
            end = shift + extent.upperBound
            return Row(
                layers: row.layers, direction: row.direction, origin: row.origin, target: row.target, shift: shift, gapStart: gapStart
            )
        }
    }

    /// Lines that are cut at the end of the row are left out, since they are drawn anew.
    private func extent(of row: Row) -> ClosedRange<CGFloat> {
        let whole = looseLines.filter { row.layers.contains($0.layers.lowerBound) && row.layers.contains($0.layers.upperBound) }
        let spans = row.layers.compactMap { extents[$0] } + whole.map(\.span)
        return spans.dropFirst().reduce(spans.first ?? 0 ... 0) { $0.union($1) }
    }

    private func middle(_ span: ClosedRange<CGFloat>) -> CGFloat { (span.lowerBound + span.upperBound) / 2 }

    private func mainSpan(_ frame: CGRect) -> ClosedRange<CGFloat> {
        graph.axis == .right ? frame.minX ... frame.maxX : frame.minY ... frame.maxY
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

    /// The line from the end of one row to the start of the next, with its label halfway. The label goes to the outer
    /// side when bridges run on the inner one.
    private func connector(
        _ fold: Fold, _ edge: LaidOutBoard.Edge, _ nodes: [LaidOutBoard.Node], direction: CGFloat
    ) -> LaidOutBoard.Edge {
        let (from, to, axis) = (nodes[fold.from].frame, nodes[fold.to].frame, graph.axis)
        let start = axis == .right ? CGPoint(x: from.midX, y: from.maxY) : CGPoint(x: from.maxX, y: from.midY)
        let end = axis == .right ? CGPoint(x: from.midX, y: to.minY) : CGPoint(x: to.minX, y: from.midY)
        let label = graph.part.links[fold.link].label.map { label -> LaidOutBoard.Label in
            let (middle, gap) = (start.moved(toward: end, by: 0.45), LayerGraph.labelGap)
            let hasBridges = !fold.bridges.isEmpty
            guard axis == .right else {
                let y = hasBridges && direction > 0 ? middle.y + gap : middle.y - gap - label.size.height
                return label.label(at: CGPoint(x: middle.x - label.size.width / 2, y: y))
            }
            let x = hasBridges && direction < 0 ? middle.x - gap - 2 - label.size.width : middle.x + gap + 2
            return label.label(at: CGPoint(x: x, y: middle.y - label.size.height / 2))
        }
        return .init(id: edge.id, curve: EdgeCurve(start: start, segments: [.line(from: start, to: end)]), label: label)
    }
}

private extension ClosedRange {
    func union(_ other: ClosedRange) -> ClosedRange {
        Swift.min(lowerBound, other.lowerBound) ... Swift.max(upperBound, other.upperBound)
    }
}
