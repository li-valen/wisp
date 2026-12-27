import CoreGraphics

/// A laid out part that can be folded into rows, the way text wraps, so that a long chain keeps its size.
///
/// Every row runs the same way, like lines of text, so a reader never has to go backward. A fold is made only where one
/// line leads from the last node of a layer to the first of the next. That line returns to the start of the next row
/// through the gap between the two, and lines that skip ahead past the fold run through the same gap. See `Bridge`.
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
        /// The place along the unfolded flow where the row starts.
        let origin: CGFloat
        let shift: CGFloat
        /// Where the gap before this row starts, across the flow.
        let gapStart: CGFloat
        /// Where its content ends across the flow.
        let end: CGFloat
        /// The lines in the gap before this row. Nil for the first one.
        let lanes: BridgeLanes?
    }

    let flat: Drawing
    let graph: LayerGraph
    private let lines: [(edge: LaidOutBoard.Edge, layer: Int, link: Int?)]
    private let folds: [Fold]
    /// What the nodes and groups of each layer cover along the flow.
    private let spans: [ClosedRange<CGFloat>]
    /// What starts in each layer covers across the flow, apart from lines that may be cut.
    private let extents: [ClosedRange<CGFloat>?]
    private let looseLines: [LooseLine]
    private let groupLayers: [ClosedRange<Int>]

    init(router: FlowRouter) {
        let (graph, lines) = (router.graph, router.lines)
        let flat = router.drawing(lines: lines.map(\.edge))
        let folds = graph.folds(places: router.places)
        self.graph = graph
        self.lines = lines
        self.flat = flat
        self.folds = folds
        groupLayers = graph.part.groups.indices.map { FlowRouter.layers(of: $0, in: graph) }
        let cut = Set(folds.flatMap { [$0.link] + $0.bridges })
        func isCut(_ link: Int?) -> Bool { link.map(cut.contains) ?? false }
        func boxes(_ edge: LaidOutBoard.Edge) -> [CGRect] { [edge.curve.bounds] + (edge.label.map { [$0.frame] } ?? []) }
        let fixed = folds.isEmpty ? [] : lines.filter { !isCut($0.link) }
        let nodes = flat.nodes.indices.map { (layer: graph.items[$0].layer, box: flat.nodes[$0].frame) }
        let groups = zip(groupLayers, flat.groups).flatMap { layers, group in
            [(layer: layers.lowerBound, box: group.frame), (layer: layers.upperBound, box: group.frame)]
        }
        let frames = zip(groupLayers, flat.groups).flatMap { layers, group in
            let (low, high) = graph.axis == .right ? (group.frame.minX, group.frame.maxX) : (group.frame.minY, group.frame.maxY)
            return [(layers.lowerBound, low), (layers.upperBound, high)].map { layer, main in
                (layer: layer, box: graph.axis.rect(main: main, cross: 0, length: 0, breadth: 0))
            }
        }
        spans = Self.extents(of: nodes + frames, graph, isAcross: false).map { $0 ?? 0 ... 0 }
        extents = Self.extents(of: nodes + groups + fixed.flatMap { line in boxes(line.edge).map { (line.layer, $0) } }, graph, isAcross: true)
        looseLines = lines.filter { isCut($0.link) }.flatMap { line in
            boxes(line.edge).map { LooseLine(layers: graph.layers(ofLink: line.link ?? 0), span: Self.span($0, isVertical: graph.axis == .right)) }
        }
    }

    private static func span(_ box: CGRect, isVertical: Bool) -> ClosedRange<CGFloat> {
        isVertical ? box.minY ... box.maxY : box.minX ... box.maxX
    }

    private static func extents(
        of boxes: [(layer: Int, box: CGRect)], _ graph: LayerGraph, isAcross: Bool
    ) -> [ClosedRange<CGFloat>?] {
        boxes.reduce(into: [ClosedRange<CGFloat>?](repeating: nil, count: graph.layers.count)) { result, item in
            let span = span(item.box, isVertical: (graph.axis == .right) == isAcross)
            result[item.layer] = result[item.layer].map { $0.union(span) } ?? span
        }
    }

    var canFold: Bool { !folds.isEmpty }

    /// Rows no longer than `limit`. Nil when a row cannot be that short, or when they reach further than `breadth`
    /// across the flow.
    func folded(limit: CGFloat, breadth: CGFloat) -> Drawing? {
        guard let rows = rows(limit: limit), let last = rows.last, last.end <= breadth + 0.01 else { return nil }
        guard rows.count > 1 else { return flat }
        let rowOfLayer = rows.enumerated().reduce(into: [Int](repeating: 0, count: graph.layers.count)) { result, row in
            for layer in row.element.layers { result[layer] = row.offset }
        }
        let moves = rows.map(move)
        let nodes = flat.nodes.indices.map { index in
            graph.part.nodes[index].placed(at: moves[rowOfLayer[graph.items[index].layer]].point(flat.nodes[index].frame.center))
        }
        let used = folds.filter { rowOfLayer[$0.end] != rowOfLayer[$0.start] }
        let bridges = used.reduce(into: [Int: Bridge]()) { bridges, fold in
            let row = rows[rowOfLayer[fold.start]]
            guard let lanes = row.lanes else { return }
            let bridge = Bridge(graph: graph, lanes: lanes, nodes: nodes, gapStart: row.gapStart)
            for link in [fold.link] + fold.bridges { bridges[link] = bridge }
        }
        let edges = lines.map { line -> LaidOutBoard.Edge in
            if let link = line.link, let bridge = bridges[link] { return bridge.edge(link, line.edge) }
            let move = moves[rowOfLayer[line.layer]]
            return line.edge.with(curve: move.curve(line.edge.curve), label: line.edge.label.map(move.label))
        }
        // Lines between rows come in from above, where the titles are.
        let traces = graph.part.groups.isEmpty ? [] : edges.map { $0.curve.points(perSegment: 8) }
        let groups = graph.part.groups.indices.map { index in
            let frame = moves[rowOfLayer[groupLayers[index].lowerBound]].rect(flat.groups[index].frame)
            return graph.part.groups[index].placed(in: frame, axis: graph.axis, lines: traces)
        }
        guard let clear = clearLabels(edges, bridges: bridges, nodes: nodes, groups: groups) else { return nil }
        return Drawing(nodes: nodes, edges: clear, groups: groups, pinX: .start, pinY: .start)
    }

    /// Finds a free place for the labels of all lines between rows. Nil when there is none.
    private func clearLabels(
        _ edges: [LaidOutBoard.Edge], bridges: [Int: Bridge], nodes: [LaidOutBoard.Node], groups: [LaidOutBoard.Group]
    ) -> [LaidOutBoard.Edge]? {
        guard bridges.keys.contains(where: { graph.part.links[$0].label != nil }) else { return edges }
        let traces = edges.map { $0.curve.points(perSegment: 16) }
        let boxes = nodes.map(\.frame) + groups.compactMap(\.title?.frame)
        return edges.indices.reduce(edges) { result, index -> [LaidOutBoard.Edge]? in
            guard let result, let link = lines[index].link, let bridge = bridges[link], let label = result[index].label else { return result }
            let others = result.indices.filter { $0 != index }.compactMap { result[$0].label?.frame } + boxes
            let free = bridge.places(for: label, of: link, along: result[index].curve).first { option in
                let room = option.frame.insetBy(dx: -2, dy: -2)
                return !others.contains(where: room.intersects) && !groups.contains { $0.frame.intersects(room) && !$0.frame.contains(room) }
                    && !traces.contains { zip($0, $0.dropFirst()).contains { room.isTouched(from: $0, to: $1) } }
            }
            guard let free else { return nil }
            return Array(result[..<index]) + [result[index].with(curve: result[index].curve, label: free)] + Array(result[(index + 1)...])
        }
    }

    // MARK: Rows

    /// Fills each row before it starts the next, so nodes that have a place keep it when more arrive.
    private func rows(limit: CGFloat) -> [Row]? {
        let last = graph.layers.count - 1
        var (ranges, start) = ([ClosedRange<Int>](), 0)
        while spans[last].upperBound - spans[start].lowerBound > limit + 0.01 {
            let origin = spans[start].lowerBound
            // A line reaches from one row into the next, and no further.
            let fold = folds.last { fold in
                fold.end >= start && spans[fold.end].upperBound - origin <= limit + 0.01
                    && fold.bridges.allSatisfy { graph.layers(ofLink: $0).lowerBound >= start }
            }
            guard let fold else { return nil }
            ranges.append(start ... fold.start - 1)
            start = fold.start
        }
        return stacked(ranges + [start ... last])
    }

    /// Moves each row past the one before it, with room for the lines between them and their labels.
    private func stacked(_ ranges: [ClosedRange<Int>]) -> [Row] {
        var end: CGFloat = 0
        return ranges.enumerated().map { index, layers in
            let extent = extent(of: layers)
            let lanes = index > 0 ? lanes(from: ranges[index - 1], to: layers) : nil
            let (gapStart, shift) = (end, end + (lanes?.room ?? 0) - extent.lowerBound)
            end = shift + extent.upperBound
            return Row(
                layers: layers, origin: spans[layers.lowerBound].lowerBound, shift: shift, gapStart: gapStart, end: end, lanes: lanes
            )
        }
    }

    /// The lines from one row to the next. Each row starts at zero along the flow.
    private func lanes(from upper: ClosedRange<Int>, to lower: ClosedRange<Int>) -> BridgeLanes? {
        folds.first { $0.start == lower.lowerBound }.map { fold in
            BridgeLanes(of: fold, in: graph) { node in
                let row = upper.contains(graph.items[node].layer) ? upper : lower
                let middle = flat.nodes[node].frame.center
                return (graph.axis == .right ? middle.x : middle.y) - spans[row.lowerBound].lowerBound
            }
        }
    }

    /// Lines that are cut at either end of the row are left out, since they are drawn anew.
    private func extent(of layers: ClosedRange<Int>) -> ClosedRange<CGFloat> {
        let whole = looseLines.filter { layers.contains($0.layers.lowerBound) && layers.contains($0.layers.upperBound) }
        let spans = layers.compactMap { extents[$0] } + whole.map(\.span)
        return spans.dropFirst().reduce(spans.first ?? 0 ... 0) { $0.union($1) }
    }

    private func move(to row: Row) -> Placement {
        let offset = graph.axis.point(-row.origin, row.shift)
        return Placement(scale: 1, x: offset.x, y: offset.y)
    }
}

extension LaidOutBoard.Edge {
    func with(curve: EdgeCurve, label: LaidOutBoard.Label?) -> Self { Self(id: id, curve: curve, label: label, isExpected: isExpected) }
}

private extension ClosedRange {
    func union(_ other: ClosedRange) -> ClosedRange {
        Swift.min(lowerBound, other.lowerBound) ... Swift.max(upperBound, other.upperBound)
    }
}
