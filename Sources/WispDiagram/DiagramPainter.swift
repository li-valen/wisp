import CoreGraphics

/// Paints one moment of a diagram. A plain function of its input: no state, no views, any thread.
struct DiagramPainter {
    let theme: CanvasTheme
    let scene: DiagramScene
    let typesetter: any DiagramTypesetter
    let cg: CGContext

    private var board: LaidOutDiagram { scene.board }
    private var scale: CGFloat { board.scale }

    func paint() {
        cg.setFillColor(theme.paper.cgColor)
        cg.fill(CGRect(origin: .zero, size: board.size))
        paintTitle()
        for face in board.faces { paintTile(of: face) }
        for face in board.faces { paintBadge(of: face) }
        let lengths = Dictionary(board.arrows.map { ($0.id, $0.route.length) }, uniquingKeysWith: { first, _ in first })
        for arrow in board.arrows { paint(arrow, lengths: lengths) }
        for arrow in board.arrows { paintLabel(of: arrow) }
        for object in board.objects { paint(object) }
    }

    private func paintTitle() {
        guard let title = board.title else { return }
        let size = typesetter.safeSize(title.latex, as: .title)
        guard size.width > 0, size.height > 0 else { return }
        let fit = min(1, title.frame.width / size.width, title.frame.height / size.height)
        let frame = CGRect(
            x: title.frame.minX, y: title.frame.midY - size.height * fit / 2, width: size.width * fit, height: size.height * fit
        )
        entering(frame, scene.progress[.title]) { text(title.latex, as: .title, in: frame, theme.ink) }
    }

    // MARK: Objects

    /// Coral leads and the label follows, so the eye is there before the symbol is.
    private func paint(_ object: LaidOutDiagram.Object) {
        let part = scene.progress[.object(object.id)]
        let strength = scene.focus.strength(of: object.id)
        let room = DiagramMetrics.objectRoom * scale
        let block = object.frame.insetBy(dx: -room, dy: -room)
        entering(object.frame.insetBy(dx: -4 * scale, dy: -4 * scale), part) {
            text(object.latex, as: .object, in: object.frame, quieted(theme.ink, DiagramShade.text, strength))
        }
        guard strength > 0 else { return }
        clipped(block, strength) {
            fill(CGPath(roundedRect: block, cornerWidth: room, cornerHeight: room, transform: nil), CanvasTheme.coral)
            text(object.latex, as: .object, in: object.frame, CanvasTheme.text(on: CanvasTheme.coral))
        }
    }

    // MARK: Arrows

    private func paint(_ arrow: LaidOutDiagram.Arrow, lengths: [Diagram.Map.ID: CGFloat]) {
        let part = scene.progress[.map(arrow.id)]
        guard part > 0 else { return }
        let shape = ArrowShape(arrow, scale: scale, tip: scene.isReduced ? 1 : Ease.out(part)) { cut in
            let over = scene.progress[.map(cut.over)]
            return cut.openness(overTip: scene.isReduced && over > 0 ? 1 : Ease.out(over), overLength: lengths[cut.over] ?? 0, scale: scale)
        }
        let tint = tint(of: arrow, isText: false)
        fading(part) {
            for line in shape.strokes { stroke(line, tint, width: shape.width) }
            stroke(shape.tail, tint, width: shape.width)
            for head in shape.heads { fill(head, tint) }
        }
    }

    private func paintLabel(of arrow: LaidOutDiagram.Arrow) {
        let part = Ease.span(scene.progress[.map(arrow.id)], 0.3, 1)
        if let tilde = arrow.tilde, part > 0 {
            fading(part) { stroke(Self.wave(tilde, scale: scale * (scene.isReduced ? 1 : Ease.out(part))), tint(of: arrow, isText: false), width: ArrowShape.lineWidth(scale) * 0.85) }
        }
        guard let label = arrow.label else { return }
        entering(label.frame.insetBy(dx: -3 * scale, dy: -3 * scale), part) {
            text(label.latex, as: .map, in: label.frame, tint(of: arrow, isText: true))
        }
    }

    /// One period of a wave along the arrow.
    private static func wave(_ tilde: LaidOutDiagram.Tilde, scale: CGFloat) -> [CGPoint] {
        let left = tilde.direction.turnedLeft
        let height = (DiagramMetrics.tildeHalfHeight - DiagramMetrics.line / 2) * scale
        return (0 ... 20).map { step in
            let part = CGFloat(step) / 20
            let along = tilde.direction * ((part - 0.5) * DiagramMetrics.tildeLength * scale)
            return tilde.center + along + left * (sin(part * 2 * .pi) * height)
        }
    }

    /// The map that must exist is the point of its diagram, so it is coral until the voice is on something else.
    private func tint(of arrow: LaidOutDiagram.Arrow, isText: Bool) -> Tint {
        let strength = max(scene.focus.strength(of: arrow.id.from), scene.focus.strength(of: arrow.id.to))
        let accent = isText && !theme.isDark ? CanvasTheme.ember : CanvasTheme.coral
        let own = arrow.kind == .dashed ? accent.mixed(with: theme.ink, scene.focus.quiet) : theme.ink
        return quieted(own, isText ? DiagramShade.text : DiagramShade.line, strength)
    }

    private func quieted(_ tint: Tint, _ shade: Double, _ strength: CGFloat) -> Tint {
        tint.mixed(with: theme.paper, shade * scene.focus.quiet * (1 - strength))
    }

    // MARK: Faces

    /// A flat tile between the arrows. It is cut out around them and their labels, so it touches nothing.
    private func paintTile(of face: LaidOutDiagram.Face) {
        let part = Ease.out(scene.progress[.face(face.id)])
        guard part > 0, let first = face.outline.first else { return }
        let path = CGMutablePath()
        path.move(to: first)
        for point in face.outline.dropFirst() { path.addLine(to: point) }
        path.closeSubpath()
        let room = 2 * DiagramMetrics.objectRoom * scale
        cg.saveGState()
        cg.beginTransparencyLayer(in: path.boundingBox, auxiliaryInfo: nil)
        fill(path, theme.paper.mixed(with: CanvasTheme.sage, faceShade * part))
        cg.setBlendMode(.clear)
        cg.addPath(path)
        cg.setLineWidth(2 * room)
        cg.setLineJoin(.round)
        cg.strokePath()
        for object in board.objects {
            let hole = object.frame.insetBy(dx: -room, dy: -room)
            fill(CGPath(roundedRect: hole, cornerWidth: room, cornerHeight: room, transform: nil), theme.paper)
        }
        cg.endTransparencyLayer()
        cg.restoreGState()
    }

    /// A ring that runs around the face: either way around gives the same map.
    private func paintBadge(of face: LaidOutDiagram.Face) {
        let part = scene.progress[.face(face.id)]
        guard let badge = face.badge, part > 0 else { return }
        let radius = badge.radius * (scene.isReduced ? 1 : Ease.overshoot(part))
        let disc = CGRect(middle: badge.center, size: CGSize(width: 2 * radius, height: 2 * radius))
        fading(part) {
            fill(CGPath(ellipseIn: disc, transform: nil), CanvasTheme.sage.mixed(with: theme.paper, 0.45 * scene.focus.quiet))
            let ring = DiagramRoute((0 ... 30).map { step in
                let angle = (-60 + CGFloat(step) * 9.6) * .pi / 180
                return badge.center + CGPoint(x: cos(angle), y: sin(angle)) * (radius * 0.52)
            })
            stroke(ring.points, CanvasTheme.plum, width: radius * 0.19)
            let (tip, along) = (ring.point(at: ring.length), ring.direction(at: ring.length))
            fill(ArrowShape.Head(tip: tip + along * (radius * 0.42), back: tip - along * (radius * 0.08)), CanvasTheme.plum)
        }
    }

    private var faceShade: Double { (theme.isDark ? 0.2 : 0.34) * (1 - 0.5 * scene.focus.quiet) }
}

/// How far things step back while the voice is on something else. Text stays legible.
private enum DiagramShade {
    static let text = 0.42
    static let line = 0.62
}

// MARK: - Motion and shapes

private extension DiagramPainter {
    /// Opens `body` from its leading edge behind a coral edge, or fades it in when motion is reduced.
    func entering(_ frame: CGRect, _ part: CGFloat, _ body: () -> Void) {
        guard part > 0 else { return }
        guard part < 1 else { return body() }
        guard !scene.isReduced else { return fading(part, body) }
        let (front, back) = (Ease.out(Ease.span(part, 0, 0.7)), Ease.inOut(Ease.span(part, 0.25, 1)))
        clipped(frame, back, body)
        cg.setFillColor(CanvasTheme.coral.cgColor)
        cg.fill(CGRect(x: frame.minX + frame.width * back, y: frame.minY, width: frame.width * max(0, front - back), height: frame.height))
    }

    func clipped(_ frame: CGRect, _ part: CGFloat, _ body: () -> Void) {
        guard part > 0 else { return }
        guard part < 1 else { return body() }
        guard !scene.isReduced else { return fading(part, body) }
        cg.saveGState()
        cg.clip(to: CGRect(x: frame.minX, y: frame.minY, width: frame.width * part, height: frame.height))
        body()
        cg.restoreGState()
    }

    /// Only while motion is reduced. Otherwise things move in at full strength.
    func fading(_ part: CGFloat, _ body: () -> Void) {
        guard scene.isReduced, part < 1 else { return body() }
        cg.saveGState()
        cg.setAlpha(part)
        cg.beginTransparencyLayer(auxiliaryInfo: nil)
        body()
        cg.endTransparencyLayer()
        cg.restoreGState()
    }

    func text(_ latex: String, as role: DiagramTextRole, in frame: CGRect, _ tint: Tint) {
        let size = typesetter.safeSize(latex, as: role)
        guard size.width > 0, frame.width > 0 else { return }
        cg.saveGState()
        cg.translateBy(x: frame.minX, y: frame.minY)
        cg.scaleBy(x: frame.width / size.width, y: frame.width / size.width)
        typesetter.draw(latex, as: role, in: cg, color: tint.cgColor)
        cg.restoreGState()
    }

    func fill(_ path: CGPath, _ tint: Tint) {
        cg.setFillColor(tint.cgColor)
        cg.addPath(path)
        cg.fillPath()
    }

    func fill(_ head: ArrowShape.Head, _ tint: Tint) {
        let along = head.tip - head.back
        let out = along.turnedLeft * (DiagramMetrics.headHalfWidth / DiagramMetrics.headLength)
        cg.setFillColor(tint.cgColor)
        cg.addLines(between: [head.tip, head.back + out, head.back - out])
        cg.closePath()
        cg.fillPath()
    }

    func stroke(_ points: [CGPoint], _ tint: Tint, width: CGFloat) {
        guard points.count > 1 else { return }
        cg.setStrokeColor(tint.cgColor)
        cg.setLineWidth(width)
        cg.setLineCap(.butt)
        cg.setLineJoin(points.count == 3 ? .miter : .round)
        cg.addLines(between: points)
        cg.strokePath()
    }
}
