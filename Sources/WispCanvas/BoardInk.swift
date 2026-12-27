import CoreGraphics

extension LaidOutBoard: InkSource {
    func elements(_ theme: CanvasTheme) -> [InkElement] { BoardInk(board: self, theme: theme).elements }
}

/// Turns a laid out board into ink, from the paper up: washes, lines, then shapes.
struct BoardInk {
    typealias Node = LaidOutBoard.Node

    /// How far the highlight reaches past the node that the voice is at. Less than the margin of the sheet and than the
    /// air between nodes, and lines stop at its edge.
    static let haloReach: CGFloat = 7
    private static let shortestSwash: CGFloat = 48
    /// From the line of the title to its underline, which stays 3 points clear of the longest descender.
    private static let swashDrop: CGFloat = 3.5

    let board: LaidOutBoard
    let theme: CanvasTheme

    /// Lines thin out more slowly than the layout shrinks, so that a dense board does not turn gray.
    var weightScale: CGFloat { max(0.8, board.scale.squareRoot()) }

    var elements: [InkElement] {
        let focused = board.nodes.first { $0.id == board.focusedID }
        let under = [title].compactMap { $0 } + board.groups.enumerated().map { group($1, index: $0) } + [focused.map(focusWash)].compactMap { $0 }
        let cards = board.columns.enumerated().flatMap { column($1, index: $0) }
        let shapes = board.nodes.flatMap(node) + [focused.map(focusRing)].compactMap { $0 }
        // Arrowheads lie on top, since one that meets a slanted border would lose half of itself under the node.
        return under + cards + chart + axis + lines + ticks + shapes + board.edges.compactMap(arrowhead)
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
        let base = label.frame.minY + (text.size.height + Self.swashDrop) * scale
        let length = min(swashLength(label.text), text.size.width) * scale
        let swash = InkStroke.line(
            [CGPoint(x: label.frame.minX + 1, y: base + 1.4), CGPoint(x: label.frame.minX + length, y: base - 1)],
            pen: InkPen(weight: 4.6 * scale, wobble: 0.9, entry: 0.75, exit: 0.3, taper: 26), seed: inkSeed(label.text)
        )
        return InkElement(key: .title, frame: label.frame, parts: [
            .text(text, at: label.frame.origin, scale: scale, theme.ink), .pen(swash, theme.accent, during: 0.2 ... 1),
        ])
    }

    /// The underline ends where a word does: the first one, or the second when the first is very short.
    private func swashLength(_ title: String) -> CGFloat {
        let words = title.split(separator: " ")
        let ends = [1, 2].map { count in
            InkTextSizes.shared.size(of: words.prefix(count).joined(separator: " "), in: .title, width: .greatestFiniteMagnitude).width
        }
        return ends[0] < Self.shortestSwash ? ends[1] : ends[0]
    }

    private func group(_ group: LaidOutBoard.Group, index: Int) -> InkElement {
        let marker = theme.marker(index)
        let path = NodeShape.rounded(radius: 16 * board.scale).path(in: group.frame)
        let outline = InkStroke.loop(path.corners, pen: pen(1.2, wobble: 1.1, entry: 0.4, exit: 0.3), overshoot: 12, seed: inkSeed("g" + group.id))
        let title = group.title.map { InkElement.Part.label($0, .node(.note), scale: board.scale, color: marker.ink) }
        return InkElement(key: .group(group.id), frame: group.frame, parts: [
            .fill(path, theme.groupWash(index)), .pen(outline, theme.paper.mixed(with: marker.ink, by: 0.7)),
        ] + (title.map { [$0] } ?? []))
    }

    // MARK: Nodes

    /// A shape with its words, and the outline. While the node has the highlight, the coral ring is its outline. The plain one
    /// is an element of its own, so that it gives way to the ring on a node that is there already, and never comes with it.
    private func node(_ node: Node) -> [InkElement] {
        let (style, scale) = (theme.node(node.kind), board.scale)
        let path = node.shape.path(in: node.frame)
        // The marker sits a touch off the outline, as if it was put down first and inked after. Inside the ring of a highlight
        // it has to fill the shape, or its edge shows on the other side of the ring.
        let isFocused = node.id == board.focusedID
        var slip = isFocused ? .identity : CGAffineTransform(translationX: 1.1 * scale, y: 1.5 * scale)
        let fill = path.copy(using: &slip) ?? path
        let outline = InkStroke.loop(path.corners, pen: pen(style.weight, entry: 0.55, exit: 0.35, taper: 9), seed: inkSeed(node.id))
        let text = LaidOutBoard.Label(text: node.text, frame: node.textFrame)
        let shape = InkElement(
            key: .node(node.id), frame: node.frame, settles: true,
            parts: [.fill(fill, style.fill)] + detail(of: node, style)
                + [.label(text, .node(node.kind), scale: scale, color: style.text, isCentered: true)]
        )
        guard !isFocused else { return [shape] }
        return [shape, InkElement(
            key: .outline(node.id), frame: node.frame, settles: true, host: .node(node.id), parts: [.pen(outline, style.outline, during: 0 ... 0.9)]
        )]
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

    /// The highlight around the node that the voice is at, a little wider by `air`. Nil for every other node.
    func halo(of id: String, air: CGFloat = 0) -> CGPath? {
        guard id == board.focusedID, let node = board.nodes.first(where: { $0.id == id }) else { return nil }
        return node.shape.path(in: node.frame).copy(
            strokingWithWidth: (Self.haloReach + air) * 2 * board.scale, lineCap: .round, lineJoin: .round, miterLimit: 1
        )
    }

    /// A highlighter behind the node that the voice has reached, just as wide on every side.
    private func focusWash(_ node: Node) -> InkElement {
        InkElement(
            key: .focusWash(node.id), frame: node.frame, settles: true, host: .node(node.id),
            parts: halo(of: node.id).map { [.fill($0, theme.accent.opacity(0.34))] } ?? []
        )
    }

    private func focusRing(_ node: Node) -> InkElement {
        let outline = InkStroke.loop(
            node.shape.path(in: node.frame).corners, pen: pen(3.2, wobble: 0.7, entry: 0.6, exit: 0.3, taper: 14), overshoot: 16, drift: 1.2,
            seed: inkSeed(node.id)
        )
        // Coral on coral would leave the start without an outline.
        let color = node.kind == .start ? theme.node(.start).outline : theme.accent
        return InkElement(key: .focusRing(node.id), frame: node.frame, settles: true, host: .node(node.id), parts: [.pen(outline, color)])
    }
}
