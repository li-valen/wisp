import CoreGraphics
import WispMath

/// A commutative diagram as ink: arrows from the engine's pen, and clean type at their ends.
///
/// Objects are in the color of all ink and maps in lilac, so the two are told apart at a glance. A map that has to exist is
/// coral, and a face that commutes is sage.
extension LaidOutDiagram: InkSource {
    func elements(_ theme: CanvasTheme) -> [InkElement] {
        let ink = DiagramInk(diagram: self, theme: theme)
        let marks = objects.first { $0.id == focusedID }.map { object in
            ink.pen.highlight(object.id, around: object.frame, frame: object.frame, room: DiagramMetrics.ringRoom, host: .node(object.id), theme: theme)
        }
        return faces.compactMap(ink.face) + [marks?.wash].compactMap { $0 } + arrows.map(ink.arrow) + objects.map(ink.object)
            + [marks?.ring].compactMap { $0 }
    }

    /// What VoiceOver says for the whole diagram.
    var spokenSummary: String {
        let names = Dictionary(objects.map { ($0.id, MathRenderer.readable($0.latex)) }, uniquingKeysWith: { first, _ in first })
        func name(_ id: String) -> String { names[id] ?? id }
        let maps = arrows.map { arrow -> String in
            let label = MathRenderer.readable(arrow.id.latex)
            let kind = Self.spokenKinds[arrow.kind].map { ", " + $0 } ?? ""
            return "\(label.isEmpty ? "A map" : label) from \(name(arrow.id.from)) to \(name(arrow.id.to))\(kind)"
        }
        let joined = Set(arrows.flatMap { [$0.id.from, $0.id.to] })
        let loose = objects.filter { !joined.contains($0.id) }.map { name($0.id) }
        let faces = faces.map { $0.ids.map(name).joined(separator: ", ") + " commutes" }
        return ([MathText.spoken(title)] + loose + maps + faces).filter { !$0.isEmpty }.joined(separator: ". ")
    }

    private static let spokenKinds: [MapKind: String] = [
        .mono: "injective", .epi: "onto", .iso: "an isomorphism", .dashed: "which has to exist", .equal: "equal",
    ]
}

private struct DiagramInk {
    private static let tildeWeight: CGFloat = 1.6
    private static let signWeight: CGFloat = 1.7
    /// The arrow of the sign that a face commutes goes almost all the way around, clockwise from the upper right.
    private static let signTurn = (start: CGFloat(-0.32), sweep: CGFloat(1.62))

    let diagram: LaidOutDiagram
    let theme: CanvasTheme

    private var scale: CGFloat { diagram.scale }
    var pen: MathPen { MathPen(scale: scale) }

    // MARK: Objects

    func object(_ object: LaidOutDiagram.Object) -> InkElement {
        InkElement(key: .node(object.id), frame: object.frame, settles: true, parts: [
            .formula(MathTypesetter.label(object.latex, as: .object), in: object.frame, scale: scale, theme.ink),
        ])
    }

    // MARK: Maps

    func arrow(_ arrow: LaidOutDiagram.Arrow) -> InkElement {
        let (id, shape) = (arrow.id, ArrowShape(arrow, scale: scale))
        let (line, words) = arrow.kind == .dashed ? (theme.accent, theme.coral.ink) : (theme.ink, theme.lilac.ink)
        let seed = "\(id.from)>\(id.to)\(id.latex)\(id.bend)"
        let shaft = shape.lines.map { piece in
            InkElement.Part.pen(
                pen.stroke(piece.points, wobble: arrow.kind == .dashed ? 0 : 0.6, seed: seed), line,
                during: 0.85 * piece.window.lowerBound ... 0.85 * piece.window.upperBound
            )
        }
        let heads = shape.heads.flatMap { pen.head(at: $0.tip, from: $0.back, length: DiagramMetrics.headLength * scale) }
        let label = arrow.label.map { [InkElement.Part.formula(MathTypesetter.label($0.latex, as: .map), in: $0.frame, scale: scale, words)] } ?? []
        // The engine names a line by its two ends, and a diagram may have several between the same two.
        let name = Board.Edge.ID(from: id.from, to: "\(id.to) \(id.latex) \(id.bend)")
        return InkElement(
            key: .edge(name), frame: arrow.label?.frame ?? CGRect(origin: arrow.route.point(at: 0), size: .zero), isLine: true,
            parts: shaft + tail(shape.tail, line) + heads.map { .pen($0, line, during: 0.65 ... 1) } + tilde(arrow, line) + label
        )
    }

    private func tail(_ barbs: [CGPoint], _ color: InkColor) -> [InkElement.Part] {
        guard barbs.count == 3 else { return [] }
        return [barbs[0], barbs[2]].map { .pen(pen.stroke([barbs[1], $0], wobble: 0, exit: 0.7, seed: "tail"), color, during: 0 ... 0.35) }
    }

    /// One period of a wave along the arrow.
    private func tilde(_ arrow: LaidOutDiagram.Arrow, _ color: InkColor) -> [InkElement.Part] {
        guard let tilde = arrow.tilde else { return [] }
        let (left, height) = (tilde.direction.turnedLeft, (DiagramMetrics.tildeHalfHeight - Self.tildeWeight / 2) * scale)
        let wave = (0 ... 20).map { step -> CGPoint in
            let part = CGFloat(step) / 20
            return tilde.center + tilde.direction * ((part - 0.5) * DiagramMetrics.tildeLength * scale) + left * (sin(part * 2 * .pi) * height)
        }
        return [.pen(pen.stroke(wave, weight: Self.tildeWeight, wobble: 0, entry: 0.6, exit: 0.6, seed: "tilde"), color, during: 0.5 ... 1)]
    }

    // MARK: Faces

    /// A wash of sage between the arrows, and an arrow that runs around: either way gives the same map.
    func face(_ face: LaidOutDiagram.Face) -> InkElement? {
        guard let badge = face.badge else { return nil }
        let wash = wash(face.tile).map { InkElement.Part.fill($0, theme.sage.tint.opacity(theme.washStrength)) }
        let arc = (0 ... 30).map { step -> CGPoint in
            let angle = (Self.signTurn.start + Self.signTurn.sweep * CGFloat(step) / 30) * .pi
            return badge.center + CGPoint(x: cos(angle), y: sin(angle)) * (badge.radius * 0.78)
        }
        let head = pen.head(at: arc[30], from: arc[26], length: badge.radius * 0.62)
        let ring = pen.stroke(arc, weight: Self.signWeight, wobble: 0.3, entry: 0.5, seed: face.ids.joined())
        let frame = CGRect(middle: badge.center, size: CGSize(width: badge.radius * 2, height: badge.radius * 2))
        return InkElement(
            key: .group(face.ids.sorted().joined(separator: " ")), frame: frame,
            parts: (wash.map { [$0] } ?? []) + [.pen(ring, theme.sage.ink, during: 0.1 ... 0.85)] + head.map { .pen($0, theme.sage.ink, during: 0.7 ... 1) }
        )
    }

    /// The tile with round corners.
    private func wash(_ corners: [CGPoint]) -> CGPath? {
        guard corners.count > 2 else { return nil }
        let path = CGMutablePath()
        path.addLines(between: corners)
        path.closeSubpath()
        let edge = path.copy(strokingWithWidth: 2 * DiagramMetrics.tileCorner * scale, lineCap: .round, lineJoin: .round, miterLimit: 1)
        return path.union(edge)
    }
}
