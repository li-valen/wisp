import CoreGraphics

/// Weights, sizes and distances at scale 1.
enum DiagramMetrics {
    static let line: CGFloat = 4
    /// Below this, lines look like hairlines next to the labels.
    static let thinnestLine: CGFloat = 1.8

    static let headLength: CGFloat = 15
    static let headHalfWidth: CGFloat = 9
    /// The part of a head that the line runs into, so that no seam shows.
    static let headOverlap: CGFloat = 3
    /// From the tip of the first head of an epi to the tip of the second.
    static let secondHead: CGFloat = 13.5
    static let tailLength: CGFloat = 10
    static let tailHalfWidth: CGFloat = 8
    static let dash: CGFloat = 12
    static let dashGap: CGFloat = 8
    static let crumb: CGFloat = 4
    static let equalLine: CGFloat = 3.2
    /// From the middle of an equal sign to the middle of each of its lines.
    static let equalOffset: CGFloat = 4.4
    static let tildeLength: CGFloat = 25
    static let tildeHalfHeight: CGFloat = 5.5
    static let tildeGap: CGFloat = 5

    /// From a label to the tip of its arrows. The block of a focused object fills exactly this ring.
    static let objectRoom: CGFloat = 10
    /// From an arrow to its own label.
    static let labelGap: CGFloat = 6
    /// From a label to anything else, and what is tried first so that labels do not crowd a crossing.
    static let clearance: CGFloat = 6
    static let comfort: CGFloat = 15
    /// From an arrow to an object that is not one of its ends.
    static let bypass: CGFloat = 9
    /// The gap on either side of an arrow that passes over another one.
    static let crossingGap: CGFloat = 5.5

    /// From the middle of a column or row to the next. Ordinary labels fit between, so they never move the grid.
    static let columnPitch: CGFloat = 150
    static let rowPitch: CGFloat = 122
    /// Wide labels push their neighbors away once the gap is down to this.
    static let columnGap: CGFloat = 84
    static let rowGap: CGFloat = 76
    static let shortestArrow: CGFloat = 46
    /// Room to the left of and above the middle of the first object, kept free from the start for what may go there.
    static let leadingRoom: CGFloat = 64
    static let topRoom: CGFloat = 62

    static let laneGap: CGFloat = 23
    static let bendRise: CGFloat = 27
    static let bendRisePart: CGFloat = 0.15
    /// How far a bent arrow starts beside the middle of its object, for each step of bend.
    static let bendShift: CGFloat = 8

    static let loopReach: CGFloat = 50
    static let loopFoot: CGFloat = 11
    static let loopWidth: CGFloat = 42

    /// How far a connecting map swings out past the rows. More on the left, where its head needs a straight end.
    static let connectingRight: CGFloat = 42
    static let connectingLeft: CGFloat = 58
    static let connectingRadius: CGFloat = 26

    static let badge: CGFloat = 16
    static let smallestBadge: CGFloat = 9
    /// The tile behind the sign of a commuting face.
    static let tileCorner: CGFloat = 14
    static let tileGap: CGFloat = 10
    /// A finished diagram grows to fill its area, up to this size of type.
    static let largestScale: CGFloat = 1.8

    /// From the middle of an arrow to the edge of its line, or of the outer one of two.
    static func halfWidth(_ kind: MapKind) -> CGFloat { kind == .equal ? equalOffset + equalLine / 2 : line / 2 }

    static func headsLength(_ kind: MapKind) -> CGFloat {
        switch kind {
        case .equal: return 0
        case .epi: return headLength + secondHead
        case .plain, .mono, .iso, .dashed: return headLength
        }
    }
}
