import CoreGraphics

public extension ScreenTexture {
    /// How much there is to read under a rectangle, in points of the screen, so that a note can keep off it.
    func reading(in area: CGRect) -> CGFloat { edges(in: area) }

    /// What can be seen on this part of the screen, as for a mark.
    func tint(in area: CGRect) -> MarkTint { MarkTint.on(colors(in: area)) }
}

/// The ink of marks, for whatever stands beside them on a screen: a light line with a soft glow of its own color, and a label in that color.
public enum MarkLook {
    public static let weight = MarkBrush.weight, thinWeight = MarkBrush.thinWeight
    public static let labelRadius = MarkBrush.labelRadius
    /// How much wider each layer under a line is, and how strong. The last one is the line itself.
    public static func layers(_ tint: MarkTint) -> [(extra: CGFloat, strength: Double)] { layers(MarkBrush.glow, tint) }
    /// The same around a label.
    public static func labelLayers(_ tint: MarkTint) -> [(extra: CGFloat, strength: Double)] { layers(MarkBrush.labelGlow, tint) }

    // A dark glow is a shadow.
    private static func layers(_ glow: [(extra: CGFloat, strength: Double)], _ tint: MarkTint) -> [(extra: CGFloat, strength: Double)] {
        (tint == .plum ? [] : glow) + [(0, 1)]
    }
}

public extension MarkStaging {
    /// What the companion takes up.
    static let companion = MarkLabels.ember

    /// For something that is there all at once, such as a note: the companion only flies to its place beside the label.
    /// - Parameter anchor: What it leans to.
    init(standing rest: CGPoint, beside anchor: CGRect, label: CGRect?) {
        let covers = CGRect(center: rest, size: Self.companion)
        self.init(
            pen: MarkPen(legs: [MarkPen.Leg(points: [rest], window: 0 ... 1)]), rest: rest, lean: Double(Self.lean(from: rest, to: anchor)),
            covers: label.map(covers.union) ?? covers, label: label
        )
    }

    /// Whether nothing is drawn on the way.
    var isStill: Bool { pen.legs.allSatisfy { $0.points.count == 1 } }

    /// Upright under its mark and leaning over to one beside it. It never stands on its head.
    internal static func lean(from rest: CGPoint, to anchor: CGRect) -> CGFloat {
        let near = anchor.nearestPoint(to: rest), toward = atan2(near.x - rest.x, rest.y - near.y)
        return abs(toward) > 2 ? 0 : max(-mostLean, min(mostLean, toward))
    }

    private static let mostLean: CGFloat = 0.7
}
