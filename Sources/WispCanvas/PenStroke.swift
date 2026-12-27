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
    private let stroke: InkStroke

    /// An open stroke along a line.
    public init(along line: [CGPoint], pen: Pen, seed: String) {
        let route = line.map { CGPoint(x: $0.x * pen.detail, y: $0.y * pen.detail) }
        stroke = InkStroke.line(route, pen: pen.enlarged, seed: inkSeed(seed)).reduced(by: pen.detail)
    }

    /// A closed shape. The end runs a little past the start, as a hand does.
    public init(around outline: CGPath, pen: Pen, seed: String) {
        var scale = CGAffineTransform(scaleX: pen.detail, y: pen.detail)
        let corners = (outline.copy(using: &scale) ?? outline).corners
        stroke = InkStroke.loop(
            corners, pen: pen.enlarged, overshoot: pen.overshoot * pen.detail, drift: pen.drift * pen.detail, seed: inkSeed(seed)
        ).reduced(by: pen.detail)
    }

    private init(_ stroke: InkStroke) { self.stroke = stroke }

    /// The same line drawn thicker, for the casing under it.
    public func widened(by extra: CGFloat) -> PenStroke { PenStroke(stroke.widened(by: extra)) }

    /// The same stroke with its line moved, for a shape that changes without being drawn anew.
    public func moved(_ move: (CGPoint) -> CGPoint) -> PenStroke {
        PenStroke(InkStroke(points: stroke.points.map(move), halfWidths: stroke.halfWidths, isFlat: stroke.isFlat))
    }

    /// The filled shape of the stroke, up to a part of its length.
    public func path(upTo part: CGFloat = 1) -> CGPath { stroke.path(upTo: part) }
}

private extension InkStroke {
    func reduced(by detail: CGFloat) -> InkStroke {
        guard detail != 1 else { return self }
        return InkStroke(
            points: points.map { CGPoint(x: $0.x / detail, y: $0.y / detail) }, halfWidths: halfWidths.map { $0 / detail }, isFlat: isFlat
        )
    }
}
