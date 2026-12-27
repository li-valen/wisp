import CoreGraphics

/// A board of text as ink: clean type, with the dots and the edges of cards from the pen, and coral where the eye should start.
extension LaidOutText: InkSource {
    private static let dotSize: CGFloat = 0.34
    private static let edgeWeight: CGFloat = 1.1

    func elements(_ theme: CanvasTheme) -> [InkElement] {
        cards.map { card($0, theme) } + [wash(theme)].compactMap { $0 } + rows.map { row($0, theme) }
    }

    private func row(_ row: Row, _ theme: CanvasTheme) -> InkElement {
        let sign = row.sign.map { InkElement.Part.text($0.text, at: $0.corner, scale: $0.scale, theme.coral.ink) }
        let words = row.words.map { InkElement.Part.text($0.text, at: $0.corner, scale: $0.scale, theme.ink) }
        return InkElement(key: .node(row.id), frame: row.frame, parts: [sign, row.dot.map { dot(at: $0, row.id, theme) }].compactMap { $0 } + words)
    }

    /// Put down once with a full pen: a little wider than high, and no two are the same.
    private func dot(at middle: CGPoint, _ id: String, _ theme: CanvasTheme) -> InkElement.Part {
        let (size, turn) = (em * Self.dotSize, CGFloat(inkSeed("dot" + id) % 60) / 100 - 0.3)
        var place = CGAffineTransform(translationX: middle.x, y: middle.y).rotated(by: turn)
        let blot = CGRect(center: .zero, size: CGSize(width: size * 1.14, height: size * 0.94))
        return .fill(CGPath(ellipseIn: blot, transform: &place), theme.accent)
    }

    private func card(_ card: Card, _ theme: CanvasTheme) -> InkElement {
        let path = NodeShape.rounded(radius: TextPageLayout.cornerRadius).path(in: card.frame)
        let pen = InkPen(weight: Self.edgeWeight, wobble: 0.7, entry: 0.5, exit: 0.4)
        let edge = InkStroke.loop(path.corners, pen: pen, overshoot: 10, seed: inkSeed("card" + card.id))
        return InkElement(key: .group("code" + card.id), frame: card.frame, parts: [.fill(path, theme.card), .pen(edge, theme.hairline)])
    }

    /// The line that the voice is on, over a stroke of the highlighter.
    private func wash(_ theme: CanvasTheme) -> InkElement? {
        guard let row = rows.first(where: { $0.id == board.focusedID }), !row.words.isEmpty else { return nil }
        let around = row.words.reduce(CGRect.null) { $0.union($1.frame) }
        let room = CGSize(width: em * 0.4, height: em * 0.08)
        return MathPen(scale: 1).highlight(row.id, around: around, frame: row.frame, room: room, host: .node(row.id), theme: theme).wash
    }
}
