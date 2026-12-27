import CoreGraphics

extension BoardLayout {
    /// Nodes along an axis in order of arrival, evenly spaced when it runs across. Lines between neighbors lie on the
    /// axis, and others arch over it from tick to tick. A line from a node to itself has no meaning here and is left out.
    static func timelineDrawing(of board: Board, area: CGSize, isCompact: Bool, measure: Measure) -> Drawing {
        let nodes = sizedNodes(board, density: isCompact ? .compact : .airy, measure: measure)
        let links = links(of: board, labelWidth: TimelineLayout.labelWidth, measure: measure).filter { $0.from != $0.to }
        let axis: FlowAxis = area.height > area.width ? .down : .right
        return TimelineLayout(nodes: nodes, links: links, axis: axis, isCompact: isCompact).drawing()
    }
}

/// The axis lies at zero across the flow.
private struct TimelineLayout {
    static let labelWidth: CGFloat = 80
    private static let widestNode: CGFloat = 204
    private static let widestCompactNode: CGFloat = 126
    private static let nodeGap: CGFloat = 18
    private static let tickRadius: CGFloat = 6
    private static let portOffset: CGFloat = 3.5
    private static let labelGap: CGFloat = 6
    private static let corner: CGFloat = 12

    let nodes: [SizedNode]
    let axis: FlowAxis
    /// Lines between neighbors, and the ones that arch.
    private let steps: [FlowLink]
    private let leaps: [FlowLink]
    /// Where each tick is along the axis.
    private let ticks: [CGFloat]
    private let stem: CGFloat

    init(nodes: [SizedNode], links: [FlowLink], axis: FlowAxis, isCompact: Bool) {
        let isStep = links.indices.map { index in
            let link = links[index]
            return abs(link.from - link.to) == 1 && !links[..<index].contains { $0.from == link.to && $0.to == link.from }
        }
        let steps = zip(links, isStep).filter(\.1).map(\.0)
        let leaps = zip(links, isStep).filter { !$0.1 }.map(\.0)
        self.nodes = nodes
        self.axis = axis
        self.steps = steps
        self.leaps = leaps
        let tallestLabel = steps.compactMap(\.label).map { axis.cross($0.size) }.max() ?? 0
        stem = leaps.isEmpty && axis == .right ? max(36, tallestLabel + Self.labelGap + 10) : 32
        ticks = Self.ticks(nodes, axis: axis, isOneSided: !leaps.isEmpty, isCompact: isCompact, labels: links.compactMap(\.label))
    }

    private static func ticks(
        _ nodes: [SizedNode], axis: FlowAxis, isOneSided: Bool, isCompact: Bool, labels: [SizedLabel]
    ) -> [CGFloat] {
        let labelRoom = (labels.map { axis.main($0.size) }.max() ?? 0) + (tickRadius + labelGap) * 2
        guard axis == .down else {
            let widest = max(isCompact ? widestCompactNode : widestNode, nodes.map(\.size.width).max() ?? 0) + nodeGap
            let pitch = max(isOneSided ? widest : widest / 2, labelRoom)
            return nodes.indices.map { CGFloat($0) * pitch }
        }
        return nodes.indices.dropFirst().reduce(into: [0]) { ticks, index in
            let room = (nodes[index - 1].size.height + nodes[index].size.height) / 2 + nodeGap
            ticks.append(ticks[index - 1] + max(room, labelRoom))
        }
    }

    func drawing() -> Drawing {
        // Nodes take turns above and below. They leave one side free when lines arch over it.
        let isOneSided = !leaps.isEmpty || axis == .down
        let sides: [CGFloat] = nodes.indices.map { isOneSided || $0 % 2 == 1 ? 1 : -1 }
        let placed = nodes.indices.map { index in
            nodes[index].placed(at: axis.point(ticks[index], sides[index] * (stem + axis.cross(nodes[index].size) / 2)))
        }
        let marks = nodes.indices.map { index in
            LaidOutBoard.Timeline.Tick(
                id: nodes[index].node.id, center: axis.point(ticks[index], 0), stemEnd: axis.point(ticks[index], sides[index] * stem)
            )
        }
        let timeline = LaidOutBoard.Timeline(
            start: axis.point((ticks.first ?? 0) - 32, 0), end: axis.point((ticks.last ?? 0) + 44, 0),
            tickRadius: Self.tickRadius, ticks: marks
        )
        return Drawing(
            nodes: placed, edges: steps.compactMap(step) + arches(), timeline: timeline,
            pinX: axis == .right ? .start : .at(Self.widestNode / 2), pinY: axis == .right ? .at(0) : .start
        )
    }

    private func step(_ link: FlowLink) -> LaidOutBoard.Edge? {
        guard let id = link.id else { return nil }
        let direction: CGFloat = link.to > link.from ? 1 : -1
        let start = axis.point(ticks[link.from] + direction * Self.tickRadius, 0)
        let end = axis.point(ticks[link.to] - direction * Self.tickRadius, 0)
        let label = link.label.map { label in
            label.label(centeredAt: axis.point(
                (ticks[link.from] + ticks[link.to]) / 2, -(Self.labelGap + axis.cross(label.size) / 2)
            ))
        }
        return LaidOutBoard.Edge(id: id, curve: EdgeCurve(start: start, segments: [.line(from: start, to: end)]), label: label)
    }

    // MARK: Arches

    /// Short arches run low and long ones high, each in a lane of its own.
    private func arches() -> [LaidOutBoard.Edge] {
        let sorted = leaps.indices.sorted { (span(leaps[$0]).count, $0) < (span(leaps[$1]).count, $1) }
        var lanes: [[Range<Int>]] = []
        let laneOf = sorted.reduce(into: [Int](repeating: 0, count: leaps.count)) { result, index in
            let span = span(leaps[index])
            let lane = lanes.firstIndex { !$0.contains(where: span.overlaps) } ?? lanes.count
            if lane == lanes.count { lanes.append([]) }
            lanes[lane].append(span)
            result[index] = lane
        }
        let stepLabels = steps.compactMap(\.label).map { axis.cross($0.size) + Self.labelGap }.max() ?? 0
        let archLabels = leaps.compactMap(\.label).map { axis.cross($0.size) + Self.labelGap }.max() ?? 0
        return leaps.indices.compactMap { index in
            arch(leaps[index], height: stepLabels + 30 + CGFloat(laneOf[index]) * (archLabels + 14))
        }
    }

    private func span(_ link: FlowLink) -> Range<Int> { min(link.from, link.to) ..< max(link.from, link.to) }

    private func arch(_ link: FlowLink, height: CGFloat) -> LaidOutBoard.Edge? {
        guard let id = link.id else { return nil }
        let direction: CGFloat = link.to > link.from ? 1 : -1
        let foot = -(Self.tickRadius * Self.tickRadius - Self.portOffset * Self.portOffset).squareRoot()
        let (first, last) = (ticks[link.from] + direction * Self.portOffset, ticks[link.to] - direction * Self.portOffset)
        let (turn, bend) = (direction * Self.corner, Self.corner * 0.4477)
        let start = axis.point(first, foot)
        let corners = (axis.point(first, Self.corner - height), axis.point(first + turn, -height))
        let others = (axis.point(last - turn, -height), axis.point(last, Self.corner - height))
        let curve = EdgeCurve(start: start, segments: [
            .line(from: start, to: corners.0),
            .init(control1: axis.point(first, bend - height), control2: axis.point(first + direction * bend, -height), end: corners.1),
            .line(from: corners.1, to: others.0),
            .init(control1: axis.point(last - direction * bend, -height), control2: axis.point(last, bend - height), end: others.1),
            .line(from: others.1, to: axis.point(last, foot)),
        ])
        // Halfway between two ticks, where no other arch comes down.
        let middle = (link.from + link.to - 1) / 2
        let label = link.label.map { label in
            label.label(centeredAt: axis.point(
                (ticks[middle] + ticks[middle + 1]) / 2, -(height + Self.labelGap + axis.cross(label.size) / 2)
            ))
        }
        return LaidOutBoard.Edge(id: id, curve: curve, label: label)
    }
}
