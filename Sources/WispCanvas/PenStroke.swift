import CoreGraphics

/// How the pen is held for something outside the drawings. Lengths are in points.
public struct Pen: Hashable, Sendable {
    public var weight: CGFloat
    /// How far the hand strays from the true line, at most.
    public var wobble: CGFloat
    /// Thickness at the two ends, as a part of the weight, and how long the stroke takes to get past it.
    public var entry: CGFloat
    public var exit: CGFloat
    public var taper: CGFloat
    /// How far a closed shape runs on past its start, and how far it has drifted outward by then.
    public var overshoot: CGFloat
    public var drift: CGFloat
    /// Small things are drawn this many times larger and then reduced, so that they keep their corners.
    public var detail: CGFloat

    public init(
        weight: CGFloat, wobble: CGFloat = 0.6, entry: CGFloat = 0.55, exit: CGFloat = 0.35, taper: CGFloat = 9,
        overshoot: CGFloat = 8, drift: CGFloat = 1.1, detail: CGFloat = 1
    ) {
        self.weight = weight
        self.wobble = wobble
        self.entry = entry
        self.exit = exit
        self.taper = taper
        self.overshoot = overshoot
        self.drift = drift
        self.detail = detail
    }

    fileprivate var enlarged: InkPen {
        InkPen(weight: weight * detail, wobble: wobble * detail, entry: entry, exit: exit, taper: taper * detail)
    }
}

/// The pen of the boards and marks, for the rest of Wisp: the companion, the panel and the menu bar icon.
///
/// The same seed always gives the same stroke. Making one costs a little, so keep strokes that do not change.
public struct PenStroke: Sendable {
    /// Still as large as it was drawn. Only the finished path is reduced, so its round ends stay round.
    private let stroke: InkStroke
    private let detail: CGFloat

    /// An open stroke along a line.
    public init(along line: [CGPoint], pen: Pen, seed: String) {
        let route = line.map { CGPoint(x: $0.x * pen.detail, y: $0.y * pen.detail) }
        self.init(InkStroke.line(route, pen: pen.enlarged, seed: inkSeed(seed)), detail: pen.detail)
    }

    /// A closed shape. The end runs a little past the start, as a hand does.
    public init(around outline: CGPath, pen: Pen, seed: String) {
        var scale = CGAffineTransform(scaleX: pen.detail, y: pen.detail)
        let corners = (outline.copy(using: &scale) ?? outline).corners
        let stroke = InkStroke.loop(
            corners, pen: pen.enlarged, overshoot: pen.overshoot * pen.detail, drift: pen.drift * pen.detail, seed: inkSeed(seed)
        )
        self.init(stroke, detail: pen.detail)
    }

    private init(_ stroke: InkStroke, detail: CGFloat) {
        self.stroke = stroke
        self.detail = detail
    }

    /// The same line drawn thicker, for the casing under it.
    public func widened(by extra: CGFloat) -> PenStroke { PenStroke(stroke.widened(by: extra * detail), detail: detail) }

    /// The same stroke with its line moved, for a shape that changes without being drawn anew.
    public func moved(_ move: (CGPoint) -> CGPoint) -> PenStroke {
        let points = stroke.points.map { point -> CGPoint in
            let place = move(CGPoint(x: point.x / detail, y: point.y / detail))
            return CGPoint(x: place.x * detail, y: place.y * detail)
        }
        return PenStroke(InkStroke(points: points, halfWidths: stroke.halfWidths, isFlat: stroke.isFlat), detail: detail)
    }

    /// The filled shape of the whole stroke.
    public var path: CGPath {
        guard detail != 1 else { return stroke.path() }
        var scale = CGAffineTransform(scaleX: 1 / detail, y: 1 / detail)
        let whole = stroke.path()
        return whole.copy(using: &scale) ?? whole
    }
}
