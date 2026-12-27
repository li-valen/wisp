import CoreGraphics

extension LaidOutBoard: InkSource {
    func elements(_ theme: CanvasTheme) -> [InkElement] { BoardInk(board: self, theme: theme).elements }
}

/// Turns a laid out board into ink, from the paper up: washes, lines, then shapes.
struct BoardInk {
    typealias Node = LaidOutBoard.Node

    let board: LaidOutBoard
    let theme: CanvasTheme

    /// Lines thin out more slowly than the layout shrinks, so that a dense board does not turn gray.
    var weightScale: CGFloat { max(0.72, board.scale.squareRoot()) }

    var elements: [InkElement] {
        let focused = board.nodes.first { $0.id == board.focusedID }
        let under = [title].compactMap { $0 } + board.groups.enumerated().map { group($1, index: $0) } + [focused.map(focusWash)].compactMap { $0 }
        let cards = board.columns.enumerated().flatMap { column($1, index: $0) }
        let shapes = board.nodes.map(node) + [focused.map(focusRing)].compactMap { $0 }
        // Arrowheads lie on top, since one that meets a slanted border would lose half of itself under the node.
        return under + cards + chart + axis + board.edges.compactMap(edge) + ticks + shapes + board.edges.compactMap(arrowhead)
    }

    func pen(_ weight: CGFloat, wobble: CGFloat = 0.8, entry: CGFloat = 1, exit: CGFloat = 1, taper: CGFloat = 10) -> InkPen {
        InkPen(weight: weight * weightScale, wobble: wobble * weightScale, entry: entry, exit: exit, taper: taper * board.scale)
    }

    // MARK: Title and groups

    private var title: InkElement? {
        guard let label = board.title else { return nil }
        // The layout gives the title a line of a set height, which is lower than usual on a very small board.
        let scale = min(1, label.frame.height / BoardLayout.titleHeight)
        let text = InkText(label.text, type: .title, width: label.frame.width / scale, height: label.frame.height / scale)
        let base = label.frame.minY + text.size.height * scale + 3 * scale
        let length = min(max(text.size.width * 0.34, 44), 96) * scale
        let swash = InkStroke.line(
            [CGPoint(x: label.frame.minX + 1, y: base + 1.4), CGPoint(x: label.frame.minX + length, y: base - 1)],
            pen: InkPen(weight: 4.2 * scale, wobble: 0.9, entry: 0.75, exit: 0.3, taper: 26), seed: inkSeed(label.text)
        )
        return InkElement(key: .title, frame: label.frame, parts: [
            .text(text, at: label.frame.origin, scale: scale, theme.ink), .pen(swash, theme.accent, during: 0.3 ... 1),
        ])
    }

    private func group(_ group: LaidOutBoard.Group, index: Int) -> InkElement {
        let marker = theme.marker(index)
        let path = NodeShape.rounded(radius: 16 * board.scale).path(in: group.frame)
        let outline = InkStroke.loop(path.corners, pen: pen(1.1, wobble: 1.1, entry: 0.4, exit: 0.3), overshoot: 12, seed: inkSeed("g" + group.id))
        let title = group.title.map { InkElement.Part.label($0, .node(.note), scale: board.scale, color: marker.ink) }
        return InkElement(key: .group(group.id), frame: group.frame, parts: [
            .fill(path, marker.tint.opacity(theme.washStrength)), .pen(outline, theme.paper.mixed(with: marker.ink, by: 0.6)),
        ] + (title.map { [$0] } ?? []))
    }

    // MARK: Nodes

    private func node(_ node: Node) -> InkElement {
        let (style, scale) = (theme.node(node.kind), board.scale)
        let path = node.shape.path(in: node.frame)
        // The marker sits a touch off the outline, as if it was put down first and inked after.
        var slip = CGAffineTransform(translationX: 1.1 * scale, y: 1.5 * scale)
        let fill = path.copy(using: &slip) ?? path
        let outline = InkStroke.loop(path.corners, pen: pen(style.weight, entry: 0.55, exit: 0.35, taper: 9), seed: inkSeed(node.id))
        let text = LaidOutBoard.Label(text: node.text, frame: node.textFrame)
        return InkElement(
            key: .node(node.id), frame: node.frame, settles: true,
            parts: [.fill(fill, style.fill), .pen(outline, style.outline, during: 0 ... 0.9)] + detail(of: node, style)
                + [.label(text, .node(node.kind), scale: scale, color: style.text, isCentered: true)]
        )
    }

    /// The final answer is boxed twice, and data has the rim of a drum.
    private func detail(of node: Node, _ style: CanvasTheme.NodeInk) -> [InkElement.Part] {
        let (scale, frame) = (board.scale, node.frame)
        switch node.kind {
        case .result:
            let inner = frame.insetBy(dx: 3.6 * scale, dy: 3.6 * scale)
            guard case let .rounded(radius) = node.shape else { return [] }
            let path = NodeShape.rounded(radius: max(radius - 3.6 * scale, 2)).path(in: inner)
            let line = InkStroke.loop(path.corners, pen: pen(0.95, wobble: 0.6, entry: 0.5, exit: 0.4), seed: inkSeed(node.id + "inner"))
            return [.pen(line, style.fill.mixed(with: style.outline, by: 0.75), during: 0.25 ... 1)]
        case .data:
            let (left, right, top) = (frame.minX + 1.5 * scale, frame.maxX - 1.5 * scale, frame.minY + 3.2 * scale)
            let rim = (0 ... 16).map { step -> CGPoint in
                let part = CGFloat(step) / 16
                return CGPoint(x: left + (right - left) * part, y: top + sin(part * .pi) * 3.4 * scale)
            }
            let line = InkStroke.line(rim, pen: pen(1, wobble: 0.3, entry: 0.6, exit: 0.6), seed: inkSeed(node.id + "rim"))
            return [.pen(line, style.fill.mixed(with: style.outline, by: 0.75), during: 0.3 ... 1)]
        case .start, .step, .decision, .note:
            return []
        }
    }

    // MARK: Focus

    /// A highlighter behind the node that the voice has reached.
    private func focusWash(_ node: Node) -> InkElement {
        let reach = 7 * board.scale
        let path = NodeShape.rounded(radius: 18 * board.scale).path(in: node.frame.insetBy(dx: -reach, dy: -reach))
        let shape = node.shape == .diamond ? NodeShape.diamond.path(in: node.frame.insetBy(dx: -reach * 1.7, dy: -reach * 1.1)) : path
        return InkElement(key: .focusWash(node.id), frame: node.frame, host: .node(node.id), parts: [.fill(shape, theme.accent.opacity(0.3))])
    }

    private func focusRing(_ node: Node) -> InkElement {
        let outline = InkStroke.loop(
            node.shape.path(in: node.frame).corners, pen: pen(3.2, wobble: 0.7, entry: 0.6, exit: 0.3, taper: 14), overshoot: 16, drift: 1.6,
            seed: inkSeed(node.id)
        )
        return InkElement(key: .focusRing(node.id), frame: node.frame, host: .node(node.id), parts: [.pen(outline, theme.accent)])
    }

    // MARK: Lines

    /// Lines between neighbors on a timeline are the axis itself, so only their label is drawn.
    private func isOnAxis(_ edge: LaidOutBoard.Edge) -> Bool { board.kind == .timeline && edge.curve.segments.count == 1 }

    private func route(of edge: LaidOutBoard.Edge) -> [CGPoint] {
        edge.curve.points(perSegment: 28).droppingEnd(2.2 * board.scale)
    }

    private func edge(_ edge: LaidOutBoard.Edge) -> InkElement? {
        let label = edge.label.map {
            InkElement.Part.label($0, .node(.note), scale: board.scale, color: theme.coral.ink, isCentered: true)
        }
        let frame = edge.label?.frame ?? CGRect(origin: edge.curve.start, size: .zero)
        let shaft = isOnAxis(edge) ? nil : InkElement.Part.pen(
            .line(route(of: edge), pen: pen(1.7, wobble: 0.7, entry: 0.8, exit: 1.05), seed: inkSeed(edge.from + ">" + edge.to)),
            color(of: edge), during: 0 ... 0.85
        )
        let parts = [shaft, label].compactMap { $0 }
        return parts.isEmpty ? nil : InkElement(key: .edge(edge.id), frame: frame, isLine: true, parts: parts)
    }

    private func arrowhead(_ edge: LaidOutBoard.Edge) -> InkElement? {
        guard !isOnAxis(edge), let tip = route(of: edge).last else { return nil }
        let head = arrowhead(at: tip, along: edge.curve.endDirection, length: 9 * board.scale, weight: 1.9)
        return InkElement(
            key: .head(edge.id), frame: CGRect(origin: tip, size: .zero), isLine: true,
            parts: head.map { .pen($0, color(of: edge), during: 0.65 ... 1) }
        )
    }

    /// The line that closes a loop gets the second pen, since it runs against the rest of the flow.
    private func color(of edge: LaidOutBoard.Edge) -> InkColor {
        board.kind == .flow && closesLoop(edge) ? theme.coral.ink : theme.ink
    }

    private func closesLoop(_ edge: LaidOutBoard.Edge) -> Bool {
        guard edge.from != edge.to else { return true }
        guard let from = board.nodes.firstIndex(where: { $0.id == edge.from }), let to = board.nodes.firstIndex(where: { $0.id == edge.to }),
              to < from else { return false }
        var (seen, open) = (Set([edge.to]), [edge.to])
        while let node = open.popLast() {
            if node == edge.from { return true }
            open += board.edges.filter { $0.from == node && seen.insert($0.to).inserted }.map(\.to)
        }
        return false
    }

    /// Two short strokes that meet at the tip.
    func arrowhead(at tip: CGPoint, along direction: CGVector, length: CGFloat, weight: CGFloat) -> [InkStroke] {
        [-1, 1].map { side in
            let angle = atan2(direction.dy, direction.dx) + .pi + CGFloat(side) * 0.47
            let end = CGPoint(x: tip.x + cos(angle) * length, y: tip.y + sin(angle) * length)
            return InkStroke.line([tip, end], pen: pen(weight, wobble: 0, exit: 0.6, taper: 6), seed: 1)
        }
    }
}

extension [CGPoint] {
    /// The same line, ending a little earlier.
    func droppingEnd(_ length: CGFloat) -> [CGPoint] {
        guard count > 1, let last else { return self }
        guard let cut = lastIndex(where: { $0.distance(to: last) > length }), cut < count - 1 else { return self }
        let next = self[cut + 1]
        let step = self[cut].distance(to: next)
        let over = Swift.max(0, length - next.distance(to: last))
        return Array(self[...cut]) + [next.moved(toward: self[cut], by: Swift.min(over / Swift.max(step, 0.001), 0.95))]
    }
}
