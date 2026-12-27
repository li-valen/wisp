import CoreGraphics
import WispMath

/// A commutative diagram as ink: arrows from the engine's pen, and clean type at their ends.
///
/// Objects are in the color of all ink and maps in lilac, so the two are told apart at a glance. A map that has to exist is
/// coral, and the sign of a face that commutes is sage.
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
            let label = arrow.label == nil ? "" : MathRenderer.readable(arrow.id.latex)
            let kind = Self.spokenKinds[arrow.kind == .plain && arrow.sign != nil ? .iso : arrow.kind].map { ", " + $0 } ?? ""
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
    private static let signWeight: CGFloat = 1.7
    /// A dashed map strays as a whole, before it is cut into dashes, so that these still lie on one line.
    private static let dashedWobble: CGFloat = 0.6
    private static let connectingWobble: CGFloat = 1.3
    /// The longest line of a diagram is the one it is about.
    private static let connectingWeight: CGFloat = 2.3
    private static let connectingLength: CGFloat = 420
    /// The arrow of the sign that a face commutes goes almost all the way around, clockwise from the upper right.
    private static let signTurn = (start: CGFloat(-0.32), sweep: CGFloat(1.62))

    let diagram: LaidOutDiagram
    let theme: CanvasTheme

    private var scale: CGFloat { diagram.scale }
    var pen: MathPen { MathPen(scale: scale) }

    // MARK: Objects

    func object(_ object: LaidOutDiagram.Object) -> InkElement {
        InkElement(key: .node(object.id), frame: object.frame, settles: true, parts: [
            .formula(
                MathTypesetter.label(object.latex, as: .object), in: object.frame, scale: scale,
                MathTypesetter.isPlain(object.latex, as: .object) ? theme.softInk : theme.ink
            ),
        ])
    }

    // MARK: Maps

    func arrow(_ arrow: LaidOutDiagram.Arrow) -> InkElement {
        let id = arrow.id
        let isDashed = arrow.kind == .dashed
        let (line, words) = isDashed ? (theme.accent, theme.coral.ink) : (theme.ink, theme.lilac.ink)
        let seed = "\(id.from)>\(id.to)\(id.latex)\(id.bend)"
        let shape = ArrowShape(arrow, along: isDashed ? swayed(arrow, seed) : nil, scale: scale, seed: inkSeed(seed))
        let weight = isDashed && isLong(arrow) ? Self.connectingWeight : MathPen.line
        let shaft = shape.lines.map { piece in
            InkElement.Part.pen(
                pen.stroke(piece.points, weight: weight, wobble: isDashed ? 0 : 0.6, seed: seed), line,
                during: 0.85 * piece.window.lowerBound ... 0.85 * piece.window.upperBound
            )
        }
        let heads = shape.heads.flatMap { pen.head(at: $0.tip, from: $0.back, length: DiagramMetrics.headLength * scale) }
        let label = arrow.label.map { label in
            InkElement.Part.formula(
                MathTypesetter.label(label.latex, as: .map), in: label.frame, scale: scale, MathTypesetter.isPlain(label.latex, as: .map) ? theme.softInk : words
            )
        }
        let sign = arrow.sign.map { InkElement.Part.formula(MathTypesetter.label(DiagramLinker.sign, as: .sign), in: $0, scale: scale, line) }
        // The engine names a line by its two ends, and a diagram may have several between the same two.
        let name = Board.Edge.ID(from: id.from, to: "\(id.to) \(id.latex) \(id.bend)")
        return InkElement(
            key: .edge(name), frame: arrow.label?.frame ?? CGRect(origin: arrow.route.point(at: 0), size: .zero), isLine: true,
            parts: shaft + tail(shape.tail, line) + heads.map { .pen($0, line, during: 0.65 ... 1) } + [sign, label].compactMap { $0 }
        )
    }

    private func isLong(_ arrow: LaidOutDiagram.Arrow) -> Bool { arrow.route.length > Self.connectingLength * scale }

    /// The way a hand takes along the route of an arrow.
    private func swayed(_ arrow: LaidOutDiagram.Arrow, _ seed: String) -> DiagramRoute {
        DiagramRoute(pen.stroke(arrow.route.points, wobble: isLong(arrow) ? Self.connectingWobble : Self.dashedWobble, seed: seed).points)
    }

    private func tail(_ barbs: [CGPoint], _ color: InkColor) -> [InkElement.Part] {
        guard barbs.count == 3 else { return [] }
        return [barbs[0], barbs[2]].map { .pen(pen.stroke([barbs[1], $0], wobble: 0, exit: 0.7, seed: "tail"), color, during: 0 ... 0.35) }
    }

    // MARK: Faces

    /// An arrow that runs around: either way gives the same map. The same sign in every face, whatever its shape.
    func face(_ face: LaidOutDiagram.Face) -> InkElement? {
        guard let badge = face.badge else { return nil }
        let arc = (0 ... 30).map { step -> CGPoint in
            let angle = (Self.signTurn.start + Self.signTurn.sweep * CGFloat(step) / 30) * .pi
            return badge.center + CGPoint(x: cos(angle), y: sin(angle)) * (badge.radius * 0.78)
        }
        let head = pen.head(at: arc[30], from: arc[26], length: badge.radius * 0.62)
        let ring = pen.stroke(arc, weight: Self.signWeight, wobble: 0.3, entry: 0.5, seed: face.ids.joined())
        let frame = CGRect(middle: badge.center, size: CGSize(width: badge.radius * 2, height: badge.radius * 2))
        return InkElement(
            key: .group(face.ids.sorted().joined(separator: " ")), frame: frame,
            parts: [.pen(ring, theme.sage.ink, during: 0.1 ... 0.85)] + head.map { .pen($0, theme.sage.ink, during: 0.7 ... 1) }
        )
    }
}
