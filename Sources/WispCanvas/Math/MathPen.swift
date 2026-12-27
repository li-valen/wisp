import CoreGraphics

/// The engine's pen, as the boards of math hold it. Weights are at scale 1.
struct MathPen {
    /// How much smaller or larger than natural the drawing is.
    let scale: CGFloat

    private static let line: CGFloat = 1.9
    private static let head: CGFloat = 2.1
    private static let headAngle: CGFloat = 0.47
    /// From a formula to the ring around it, and to the edge of the highlight behind it.
    static let ringRoom: CGFloat = 5
    static let washRoom: CGFloat = 8
    private static let ringWeight: CGFloat = 2.6

    /// Lines thin out more slowly than the drawing shrinks, or a dense one would turn gray.
    private var strength: CGFloat { max(0.72, scale.squareRoot()) }

    /// Along a route, exactly from its start to its end.
    func stroke(_ route: [CGPoint], weight: CGFloat = line, wobble: CGFloat = 0.6, entry: CGFloat = 0.85, exit: CGFloat = 1, seed: String) -> InkStroke {
        let pen = InkPen(weight: weight * strength, wobble: wobble * strength, entry: entry, exit: exit, taper: 9 * scale)
        return .line(route, pen: pen, seed: inkSeed(seed))
    }

    /// Two short strokes that meet at the tip. `back` is a point on the line that the head sits on.
    func head(at tip: CGPoint, from back: CGPoint, length: CGFloat) -> [InkStroke] {
        let angle = atan2(back.y - tip.y, back.x - tip.x)
        return [-1, 1].map { side in
            let turned = angle + side * Self.headAngle
            let end = CGPoint(x: tip.x + cos(turned) * length, y: tip.y + sin(turned) * length)
            let pen = InkPen(weight: Self.head * strength, wobble: 0, exit: 0.6, taper: 6 * scale)
            return .line([tip, end], pen: pen, seed: 1)
        }
    }

    /// The coral that the voice carries from one thing to the next: a highlighter behind it, and a ring around it.
    func highlight(_ id: String, around frame: CGRect, host: InkElement.Key, theme: CanvasTheme) -> (wash: InkElement, ring: InkElement) {
        func shape(_ room: CGFloat) -> CGPath {
            let box = frame.insetBy(dx: -room * scale, dy: -room * scale)
            return NodeShape.rounded(radius: min(box.height / 2, 12 * scale)).path(in: box)
        }
        let pen = InkPen(weight: Self.ringWeight * strength, wobble: 0.7 * strength, entry: 0.6, exit: 0.3, taper: 14 * scale)
        let ring = InkStroke.loop(shape(Self.ringRoom).corners, pen: pen, overshoot: 16 * scale, seed: inkSeed(id))
        return (
            InkElement(key: .focusWash(id), frame: frame, host: host, parts: [.fill(shape(Self.washRoom), theme.accent.opacity(0.3))]),
            InkElement(key: .focusRing(id), frame: frame, host: host, parts: [.pen(ring, theme.accent)])
        )
    }
}
