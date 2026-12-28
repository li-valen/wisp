import CoreGraphics

public extension ScreenTexture {
    /// How much there is to read under a rectangle, in points of the screen, so that a note can keep off it.
    func reading(in area: CGRect) -> CGFloat { edges(in: area) }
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
