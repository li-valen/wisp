import CoreGraphics

/// Turns the layers and lanes of a part into frames and lines.
///
/// A line bends only in the gaps between layers, and passes each layer straight along a lane that is its own. That is
/// why it cannot touch another node or a label.
struct FlowRouter {
    private struct Band {
        let start: CGFloat
        let length: CGFloat
        var end: CGFloat { start + length }
        var middle: CGFloat { start + length / 2 }
    }

    /// The stretch of a line that keeps its lane.
    private struct Run {
        let start: CGFloat
        let end: CGFloat
        let cross: CGFloat
    }

    /// Straight line behind an arrowhead.
    private static let headRun: CGFloat = 9
    private static let snap: CGFloat = 5

    let graph: LayerGraph
    let places: [CGFloat]
    let spans: [GroupRoom.Span]
    private let bands: [Band]
    /// Straight line before each layer, longer where the title of a group is in the way.
    private let straightEnds: [CGFloat]
    private let ports: PortOffsets

    init(graph: LayerGraph, places: [CGFloat], spans: [GroupRoom.Span]) {
        self.graph = graph
        self.places = places
        self.spans = spans
        let titles = Self.titleRooms(graph)
        straightEnds = titles.map { max(Self.headRun, $0) }
        bands = Self.bands(graph, places: places, titleRooms: titles)
        ports = PortOffsets(graph: graph, places: places)
    }

    /// Every line with the layer it starts in, and its link unless it is a loop.
    var lines: [(edge: LaidOutBoard.Edge, layer: Int, link: Int?)] {
        let links = graph.part.links.indices.compactMap { link in
            edge(link).map { (edge: $0, layer: graph.items[graph.chains[link][0]].layer, link: Optional(link)) }
        }
        return links + graph.part.loops.sorted { $0.key < $1.key }.compactMap { node, link in
            loop(node, link).map { (edge: $0, layer: graph.items[node].layer, link: nil) }
        }
    }

    func drawing(lines: [LaidOutBoard.Edge]) -> Drawing {
        let nodes = graph.part.nodes.indices.map { graph.part.nodes[$0].placed(at: center(of: $0)) }
        let traces = graph.part.groups.isEmpty ? [] : lines.map { $0.curve.points(perSegment: 8) }
        let groups = graph.part.groups.indices.map { group($0, lines: traces) }
        let root = graph.part.nodes.isEmpty ? 0 : places[0]
        return Drawing(
            nodes: nodes, edges: lines, groups: groups,
            pinX: graph.axis == .right ? .start : .at(root), pinY: graph.axis == .right ? .at(root) : .start
        )
    }

    private func center(of node: Int) -> CGPoint {
        graph.axis.point(bands[graph.items[node].layer].middle, places[node])
    }
}

// MARK: - Layers

private extension FlowRouter {
    static func layers(of group: Int, in graph: LayerGraph) -> ClosedRange<Int> {
        let layers = graph.items.filter { $0.group == group }.map(\.layer)
        return (layers.min() ?? 0) ... (layers.max() ?? 0)
    }

    /// Room before each layer for the titles of groups that start there, when the flow runs down.
    static func titleRooms(_ graph: LayerGraph) -> [CGFloat] {
        graph.part.groups.indices.reduce(into: [CGFloat](repeating: 0, count: graph.layers.count)) { rooms, group in
            guard graph.axis == .down, let title = graph.part.groups[group].title else { return }
            let first = layers(of: group, in: graph).lowerBound
            rooms[first] = max(rooms[first], title.size.height + GroupRoom.titleGap + GroupRoom.padding)
        }
    }

    private static func bands(_ graph: LayerGraph, places: [CGFloat], titleRooms: [CGFloat]) -> [Band] {
        let spans = graph.part.groups.indices.map { layers(of: $0, in: graph) }
        var reach = [CGFloat](repeating: 0, count: graph.layers.count)
        for chain in graph.chains {
            for (low, high) in zip(chain, chain.dropFirst()) {
                let layer = graph.items[high].layer
                reach[layer] = max(reach[layer], abs(places[low] - places[high]))
            }
        }
        return graph.layers.indices.reduce(into: []) { bands, layer in
            let length = graph.layers[layer].map { graph.items[$0].main }.max() ?? 0
            guard let last = bands.last else {
                bands.append(Band(start: 0, length: length))
                return
            }
            let hasLabel = graph.isLabelLayer[layer] || graph.isLabelLayer[layer - 1]
            let base: CGFloat = graph.axis == .right ? (hasLabel ? 28 : 56) : (hasLabel ? 22 : 44)
            let stretch = min(36, reach[layer] * 0.14)
            let isEdgeOfGroup = spans.contains { $0.lowerBound == layer || $0.upperBound == layer - 1 }
            let frameRoom = isEdgeOfGroup ? GroupRoom.padding + titleRooms[layer] : 0
            bands.append(Band(start: last.end + base + stretch + frameRoom, length: length))
        }
    }

    func group(_ index: Int, lines: [[CGPoint]]) -> LaidOutBoard.Group {
        let (axis, group) = (graph.axis, graph.part.groups[index])
        let layers = Self.layers(of: index, in: graph)
        let titleHeight = group.title.map { $0.size.height + GroupRoom.titleGap } ?? 0
        let start = bands[layers.lowerBound].start - GroupRoom.padding - (axis == .down ? titleHeight : 0)
        let end = bands[layers.upperBound].end + GroupRoom.padding
        let span = spans[index]
        let frame = axis.rect(main: start, cross: span.low, length: end - start, breadth: span.high - span.low)
        let strip = CGRect(
            x: frame.minX + GroupRoom.padding, y: frame.minY + GroupRoom.padding * 0.75,
            width: frame.width - GroupRoom.padding * 2, height: group.title?.size.height ?? 0
        )
        return LaidOutBoard.Group(
            id: group.id, title: group.title.map { BoardLayout.groupTitle($0, in: strip, lines: lines) }, frame: frame
        )
    }
}

// MARK: - Lines

private extension FlowRouter {
    func edge(_ link: Int) -> LaidOutBoard.Edge? {
        guard let id = graph.part.links[link].id else { return nil }
        let chain = graph.chains[link]
        let isReversed = graph.isReversed[link]
        let runs = chain.indices.map { run(at: $0, of: chain, isReversed: isReversed) }
        let layers = chain.map { graph.items[$0].layer }
        let curve = graph.returnsFromBelow(link, places: places) ? returning(through: runs, layers: layers, to: chain[0])
            : curve(through: runs, layers: layers, isReversed: isReversed)
        let label = chain.first { graph.items[$0].role == .label }.flatMap { label(of: link, at: $0) }
        return LaidOutBoard.Edge(id: id, curve: isReversed ? curve.reversed : curve, label: label)
    }

    private func run(at index: Int, of chain: [Int], isReversed: Bool) -> Run {
        let item = chain[index]
        let band = bands[graph.items[item].layer]
        guard index == 0 || index == chain.count - 1 else { return Run(start: band.start, end: band.end, cross: places[item]) }
        let isLower = index == 0
        let port = ports.offset(of: item, isAfter: isLower, isArriving: isLower == isReversed)
        let offset = port + straightening(chain, isLower: isLower, isReversed: isReversed)
        let node = graph.part.nodes[item]
        let reach = node.shape.reach(half: graph.axis.main(node.size) / 2, across: graph.axis.cross(node.size) / 2, offset: offset)
        let cross = places[item] + offset
        return isLower ? Run(start: band.middle + reach, end: band.end, cross: cross)
            : Run(start: band.start, end: band.middle - reach, cross: cross)
    }

    /// Two ends that are only just out of line meet halfway, which makes the line straight.
    private func straightening(_ chain: [Int], isLower: Bool, isReversed: Bool) -> CGFloat {
        guard chain.count == 2 else { return 0 }
        let low = places[chain[0]] + ports.offset(of: chain[0], isAfter: true, isArriving: isReversed)
        let high = places[chain[1]] + ports.offset(of: chain[1], isAfter: false, isArriving: !isReversed)
        guard abs(high - low) <= Self.snap else { return 0 }
        return (isLower ? high - low : low - high) / 2
    }

    private func curve(through runs: [Run], layers: [Int], isReversed: Bool) -> EdgeCurve {
        let axis = graph.axis
        let start = axis.point(runs[0].start, runs[0].cross)
        var segments: [EdgeCurve.Segment] = []
        func addLine(to main: CGFloat, _ cross: CGFloat) {
            let (last, end) = (segments.last?.end ?? start, axis.point(main, cross))
            if last.distance(to: end) > 0.01 { segments.append(.line(from: last, to: end)) }
        }
        for index in runs.indices.dropFirst() {
            let (previous, next) = (runs[index - 1], runs[index])
            guard abs(previous.cross - next.cross) > 0.01 else { continue }
            let from = previous.end + (index == 1 && isReversed ? Self.headRun : 0)
            let to = next.start - straightEnds[layers[index]]
            addLine(to: from, previous.cross)
            let middle = (from + to) / 2
            segments.append(.init(
                control1: axis.point(middle, previous.cross), control2: axis.point(middle, next.cross), end: axis.point(to, next.cross)
            ))
        }
        addLine(to: runs[runs.count - 1].end, runs[runs.count - 1].cross)
        return EdgeCurve(start: start, segments: segments)
    }

    /// Keeps its lane until it is under its target, and turns up into it. That keeps the end of a loop apart from the
    /// lines that leave the same node. Runs from the target, like all lines before they are reversed.
    private func returning(through runs: [Run], layers: [Int], to node: Int) -> EdgeCurve {
        let (axis, size, lane) = (graph.axis, graph.part.nodes[node].size, runs[1].cross)
        let (middle, border) = (bands[graph.items[node].layer].middle, places[node] + graph.axis.cross(size) / 2)
        let round = min(12, lane - border)
        let bend = round * 0.4477
        let start = axis.point(middle, border)
        let turn = axis.point(middle, lane - round)
        let corner = EdgeCurve.Segment(
            control1: axis.point(middle, lane - bend), control2: axis.point(middle + bend, lane), end: axis.point(middle + round, lane)
        )
        let rest = curve(through: [Run(start: middle + round, end: runs[0].end, cross: lane)] + runs.dropFirst(), layers: layers, isReversed: false)
        return EdgeCurve(start: start, segments: (start.distance(to: turn) > 0.01 ? [.line(from: start, to: turn)] : []) + [corner] + rest.segments)
    }

    func label(of link: Int, at item: Int) -> LaidOutBoard.Label? {
        guard let label = graph.part.links[link].label else { return nil }
        let axis = graph.axis
        let main = bands[graph.items[item].layer].middle - axis.main(label.size) / 2
        let cross = axis == .right ? places[item] - LayerGraph.labelGap - label.size.height : places[item] + LayerGraph.labelGap
        return label.label(at: axis.point(main, cross))
    }

    func loop(_ node: Int, _ link: FlowLink) -> LaidOutBoard.Edge? {
        guard let id = link.id else { return nil }
        let shaped = graph.part.nodes[node]
        let loop = LoopCurve(axis: graph.axis, sign: 1, center: center(of: node), size: shaped.size, shape: shaped.shape)
        return LaidOutBoard.Edge(id: id, curve: loop.curve, label: link.label.map(loop.label))
    }
}

extension LayerGraph {
    /// Whether the line of a link that runs back has a lane well below its target, with nothing in between.
    func returnsFromBelow(_ link: Int, places: [CGFloat]) -> Bool {
        let (target, next) = (chains[link][0], chains[link][1])
        guard isReversed[link], part.links[link].id != nil, part.loops[target] == nil else { return false }
        let isLast = layers[items[target].layer].allSatisfy { items[$0].role != .node || places[$0] <= places[target] }
        return isLast && places[next] > places[target] + items[target].after + 16
    }
}

/// Lines share one point where they leave a side of a node, and another where they arrive.
/// The flow keeps the middle of the side, so that it runs straight, and lines against it go beside.
struct PortOffsets {
    private static let spread: CGFloat = 12
    private let offsets: [CGFloat]

    init(graph: LayerGraph, places: [CGFloat]) {
        let nodes = graph.part.nodes
        var sums = [(place: CGFloat, count: CGFloat)](repeating: (0, 0), count: nodes.count * 4)
        for (link, chain) in graph.chains.enumerated() where graph.part.links[link].id != nil {
            let (first, last) = (chain[0], chain[chain.count - 1])
            let ends = [
                (Self.slot(first, isAfter: true, isArriving: graph.isReversed[link]), chain[1]),
                (Self.slot(last, isAfter: false, isArriving: !graph.isReversed[link]), chain[chain.count - 2]),
            ]
            for (slot, neighbor) in ends { sums[slot] = (sums[slot].place + places[neighbor], sums[slot].count + 1) }
        }
        offsets = sums.indices.map { slot in
            let (own, other) = (sums[slot], sums[slot ^ 1])
            let isAgainstFlow = slot & 3 == 0 || slot & 3 == 3
            guard isAgainstFlow, own.count > 0, other.count > 0 else { return 0 }
            let spread = min(Self.spread, graph.axis.cross(nodes[slot / 4].size) * 0.3)
            return own.place / own.count < other.place / other.count ? -spread : spread
        }
    }

    func offset(of node: Int, isAfter: Bool, isArriving: Bool) -> CGFloat {
        offsets[Self.slot(node, isAfter: isAfter, isArriving: isArriving)]
    }

    private static func slot(_ node: Int, isAfter: Bool, isArriving: Bool) -> Int {
        node * 4 + (isAfter ? 2 : 0) + (isArriving ? 1 : 0)
    }
}

/// A line from a node back to itself, on one of its sides.
struct LoopCurve {
    /// How far it can reach beyond the node.
    static let room: CGFloat = 24
    private static let halfWidth: CGFloat = 10

    let axis: FlowAxis
    /// 1 for the side after the node across the flow, -1 for the side before it.
    let sign: CGFloat
    let center: CGPoint
    let size: CGSize
    let shape: NodeShape

    private var main: CGFloat { axis == .right ? center.x : center.y }
    private var cross: CGFloat { axis == .right ? center.y : center.x }

    var curve: EdgeCurve {
        let half = min(Self.halfWidth, axis.main(size) * 0.2)
        let border = shape.reach(half: axis.cross(size) / 2, across: axis.main(size) / 2, offset: half)
        // A cubic reaches three quarters of the way to its control points.
        let peak = (axis.cross(size) / 2 + Self.room - border) / 0.75 + border
        let segment = EdgeCurve.Segment(
            control1: axis.point(main + half * 1.9, cross + sign * peak), control2: axis.point(main - half * 1.9, cross + sign * peak),
            end: axis.point(main - half, cross + sign * border)
        )
        return EdgeCurve(start: axis.point(main + half, cross + sign * border), segments: [segment])
    }

    func label(_ label: SizedLabel) -> LaidOutBoard.Label {
        let distance = axis.cross(size) / 2 + Self.room + LayerGraph.labelGap + axis.cross(label.size) / 2
        return label.label(centeredAt: axis.point(main, cross + sign * distance))
    }
}
