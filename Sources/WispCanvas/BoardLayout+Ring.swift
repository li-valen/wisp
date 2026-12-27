import CoreGraphics

extension BoardLayout {
    /// Small steps keep a common ring tight. Larger ones after that end the search soon for a crowded one.
    private static let growths = [CGFloat](repeating: 1.12, count: 16) + [CGFloat](repeating: 1.3, count: 14)

    /// Nodes on a ring, clockwise from the top in the order the lines lead. The ring keeps its size while there is
    /// room and grows only when nodes, lines or labels would touch.
    static func ringDrawing(of board: Board, area: CGSize, isCompact: Bool, measure: Measure) -> Drawing {
        let nodes = sizedNodes(board, density: isCompact ? .compact : .airy, measure: measure)
        let links = links(of: board, measure: measure)
        let order = ringOrder(count: nodes.count, links: links)
        let widest = nodes.map(\.size.width).max() ?? 0
        let tallest = nodes.map(\.size.height).max() ?? 0
        let across = max(90, min(290, (area.width - widest) / 2))
        let down = max(80, min(185, (area.height - tallest) / 2))
        var radii = CGSize(width: min(across, down * 1.6), height: min(down, across * 1.2))
        for growth in growths {
            let ring = Ring(nodes: nodes, order: order, links: links, radii: radii)
            if let drawing = ring.drawing(isStrict: true) { return drawing }
            radii = CGSize(width: radii.width * growth, height: radii.height * growth)
        }
        return Ring(nodes: nodes, order: order, links: links, radii: radii).drawing(isStrict: false) ?? Drawing()
    }

    /// Follows the first line out of each node to one that has no place yet, then goes on with the next to arrive.
    private static func ringOrder(count: Int, links: [FlowLink]) -> [Int] {
        var order: [Int] = []
        var isPlaced = [Bool](repeating: false, count: count)
        for start in 0 ..< count {
            var next: Int? = isPlaced[start] ? nil : start
            while let node = next {
                order.append(node)
                isPlaced[node] = true
                next = links.first { $0.from == node && !isPlaced[$0.to] }?.to
            }
        }
        return order
    }
}

/// One size of ring. The ring's middle is at zero.
private struct Ring {
    private static let nodeGap: CGFloat = 12
    private static let lineGap: CGFloat = 7
    private static let shortestLine: CGFloat = 28
    /// From a line to the nearest corner of the words, which fill the middle of the frame of their label.
    private static let labelAir: CGFloat = 10
    private static let wordsInset: CGFloat = 0.2
    private static let slides = 6

    let nodes: [SizedNode]
    let links: [FlowLink]
    let radii: CGSize
    private let placed: [LaidOutBoard.Node]
    /// The place of each node on the ring, counted from the first.
    private let slots: [Int]
    private let order: [Int]

    init(nodes: [SizedNode], order: [Int], links: [FlowLink], radii: CGSize) {
        let slots = order.enumerated().reduce(into: [Int](repeating: 0, count: nodes.count)) { $0[$1.element] = $1.offset }
        let ring = nodes.count > 1 ? radii : .zero
        self.nodes = nodes
        self.links = links
        self.radii = radii
        self.slots = slots
        self.order = order
        placed = nodes.indices.map { nodes[$0].placed(at: RingPath.point(at: Self.angle(slots[$0], of: nodes.count), on: ring)) }
    }

    /// Two nodes sit side by side, and more start at the top.
    private static func angle(_ slot: Int, of count: Int) -> CGFloat {
        (count == 2 ? .pi : -.pi / 2) + 2 * .pi * CGFloat(slot) / CGFloat(max(count, 1))
    }

    /// Nil when strict and something touches.
    func drawing(isStrict: Bool) -> Drawing? {
        if isStrict, hasCrowdedNodes { return nil }
        // From the node in each slot to the one in the next.
        let sweeps = RingSweep.around(order.map { placed[$0] })
        let pairs = Set(links.map { [$0.from, $0.to] })
        var curves: [EdgeCurve] = []
        for link in links {
            guard let curve = curve(of: link, sweeps: sweeps, hasTwin: pairs.contains([link.to, link.from])) else {
                if isStrict { return nil }
                curves.append(EdgeCurve(start: placed[link.from].frame.center, segments: []))
                continue
            }
            if isStrict, isBlocked(curve, link) { return nil }
            curves.append(curve)
        }
        guard let labels = RingLabels(nodes: placed.map(\.frame), lines: curves.map { $0.points(perSegment: 10) })
            .placed(zip(links, curves).map { link, curve in options(for: link, curve) }, isStrict: isStrict) else { return nil }
        let edges = links.indices.compactMap { index in
            links[index].id.map { LaidOutBoard.Edge(id: $0, curve: curves[index], label: labels[index]) }
        }
        return Drawing(nodes: placed, edges: edges, pinX: .middle, pinY: .middle)
    }

    private var hasCrowdedNodes: Bool {
        placed.indices.contains { i in
            let room = placed[i].frame.insetBy(dx: -Self.nodeGap, dy: -Self.nodeGap)
            return placed[(i + 1)...].contains { $0.frame.intersects(room) }
        }
    }

    private func isBlocked(_ curve: EdgeCurve, _ link: FlowLink) -> Bool {
        if link.from != link.to, curve.start.distance(to: curve.end) < Self.shortestLine { return true }
        let box = curve.bounds
        let near = placed.indices.filter { node in
            node != link.from && node != link.to && placed[node].frame.insetBy(dx: -Self.lineGap, dy: -Self.lineGap).intersects(box)
        }
        guard !near.isEmpty else { return false }
        let points = curve.points(perSegment: 24)
        return near.contains { node in
            let frame = placed[node].frame.insetBy(dx: -Self.lineGap, dy: -Self.lineGap)
            return zip(points, points.dropFirst()).contains { frame.isTouched(from: $0, to: $1) }
        }
    }
}

// MARK: - Lines

private extension Ring {
    /// Neighbors are joined along the ring and others by a chord that bends toward the middle.
    /// When two neighbors point at each other, the line that runs backward takes the chord.
    func curve(of link: FlowLink, sweeps: [EdgeCurve], hasTwin: Bool) -> EdgeCurve? {
        guard link.from != link.to else { return loop(on: link.from).curve }
        let count = nodes.count
        let step = (slots[link.to] - slots[link.from] + count) % count
        let (from, to) = (placed[link.from], placed[link.to])
        if step == 1 || (step == count - 1 && !hasTwin) {
            return step == 1 ? sweeps[slots[link.from]] : sweeps[slots[link.to]].reversed
        }
        return RingPath.chord(from: from.frame.center, to: to.frame.center, twist: hasTwin ? 0.14 : 0).trimmed(between: from, and: to)
    }

    /// On the side that faces away from the middle.
    func loop(on node: Int) -> LoopCurve {
        let center = placed[node].frame.center
        let isBesideMiddle = abs(center.x) / radii.width > abs(center.y) / radii.height
        return LoopCurve(
            axis: isBesideMiddle ? .down : .right, sign: (isBesideMiddle ? center.x : center.y) > 0.01 ? 1 : -1,
            center: center, size: nodes[node].size, shape: nodes[node].shape
        )
    }

    /// Places for a label, best first: outside the ring at the middle of an arc, then along the line on either side. Each is
    /// worked out only when it is tried.
    func options(for link: FlowLink, _ curve: EdgeCurve) -> [() -> LaidOutBoard.Label] {
        guard let label = link.label else { return [] }
        guard link.from != link.to else { return [{ loop(on: link.from).label(label) }] }
        let points = curve.points(perSegment: 24)
        guard points.count > 2 else { return [] }
        return [0.5, 0.4, 0.6, 0.3, 0.7, 0.22, 0.78].flatMap { part -> [() -> LaidOutBoard.Label] in
            let index = max(1, min(points.count - 2, Int((CGFloat(points.count - 1) * part).rounded())))
            let (point, before, after) = (points[index], points[index - 1], points[index + 1])
            let length = max(before.distance(to: after), 0.001)
            let normal = CGVector(dx: (after.y - before.y) / length, dy: (before.x - after.x) / length)
            let outward: CGFloat = normal.dx * point.x + normal.dy * point.y >= 0 ? 1 : -1
            return [outward, -outward].map { side in
                { near(points, at: point, along: CGVector(dx: normal.dx * side, dy: normal.dy * side), label) }
            }
        }
    }

    /// Slides a label toward its line until the nearest corner of its words is as far away as it should be. It can never slide
    /// too far, since no step is longer than the room that is left.
    func near(_ line: [CGPoint], at point: CGPoint, along normal: CGVector, _ label: SizedLabel) -> LaidOutBoard.Label {
        func placed(_ distance: CGFloat) -> LaidOutBoard.Label {
            label.label(centeredAt: CGPoint(x: point.x + normal.dx * distance, y: point.y + normal.dy * distance))
        }
        let start = abs(normal.dx) * label.size.width / 2 + abs(normal.dy) * label.size.height / 2 + Self.labelAir
        let distance = (0 ..< Self.slides).reduce(start) { distance, _ in
            let frame = placed(distance).frame.insetBy(dx: 0, dy: label.size.height * Self.wordsInset)
            let air = zip(line, line.dropFirst()).map { frame.distance(toLineFrom: $0, to: $1) }.min() ?? Self.labelAir
            return distance - (air - Self.labelAir)
        }
        return placed(distance)
    }
}

/// Picks a clear place for each label.
private struct RingLabels {
    let nodes: [CGRect]
    let lines: [[CGPoint]]

    func placed(_ options: [[() -> LaidOutBoard.Label]], isStrict: Bool) -> [LaidOutBoard.Label?]? {
        var taken: [LaidOutBoard.Label?] = []
        for choices in options {
            let labels = taken.compactMap { $0?.frame }
            let free = choices.lazy.map { $0() }.first { isClear($0.frame.insetBy(dx: -3, dy: -3), of: labels) }
            if isStrict, free == nil, !choices.isEmpty { return nil }
            taken.append(free ?? choices.first?())
        }
        return taken
    }

    private func isClear(_ frame: CGRect, of labels: [CGRect]) -> Bool {
        !nodes.contains(where: frame.intersects) && !labels.contains(where: frame.intersects)
            && !lines.contains { line in zip(line, line.dropFirst()).contains { frame.isTouched(from: $0, to: $1) } }
    }
}
