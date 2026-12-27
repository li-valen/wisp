import CoreGraphics

/// Sizes and distances at scale 1. `MathPen` has the weights.
enum DiagramMetrics {
    /// The sizes of the math, in points.
    static let objectType: CGFloat = 24
    static let mapType: CGFloat = 16
    /// The wave of an isomorphism, which is a small sign and has to be seen next to a label.
    static let signType: CGFloat = 20

    /// The room that a line takes, which is a little more than its ink because the hand strays.
    static let line: CGFloat = 2.4
    static let headLength: CGFloat = 9
    static let headHalfWidth: CGFloat = 5.4
    /// From the tip of the first head of an epi to the tip of the second.
    static let secondHead: CGFloat = 6.5
    static let tailLength: CGFloat = 7
    static let tailHalfWidth: CGFloat = 4.8
    static let dash: CGFloat = 7
    static let dashGap: CGFloat = 4.8
    static let crumb: CGFloat = 2.4
    static let equalLine: CGFloat = 1.9
    /// From the middle of an equal sign to the middle of each of its lines.
    static let equalOffset: CGFloat = 2.6
    /// How much longer or shorter than usual a dash may be.
    static let dashPlay: CGFloat = 0.1

    /// From an object to the ring around it.
    static let ringRoom = CGSize(width: 8, height: 6)
    /// From an object to the tip of its arrows. The ring fits in between with a little air, whether there is one or not, so
    /// that nothing moves when the voice goes on.
    static let objectRoom: CGFloat = 13
    /// From an arrow to its own label.
    static let labelGap: CGFloat = 4
    /// The same for the wave of an isomorphism, which belongs to its arrow.
    static let signGap: CGFloat = 2.8
    /// From a label to anything else, and what is tried first so that labels do not crowd a crossing.
    static let clearance: CGFloat = 3.6
    static let comfort: CGFloat = 9
    /// The label of a connecting map keeps this far from the maps that it crosses and from their labels, or it would seem to
    /// be one of theirs. The most first.
    static let crossingComfort: [CGFloat] = [48, 40, 32, 24, 16]
    /// How much further than usual a label may be from its arrow when nothing else helps.
    static let straying: [CGFloat] = [7, 14, 21]
    /// From an arrow to an object that is not one of its ends.
    static let bypass: CGFloat = 5.4
    /// The gap on either side of an arrow that passes over another one.
    static let crossingGap: CGFloat = 3.4

    /// From the middle of a column or row to the next. Ordinary labels fit between, so they never move the grid.
    static let columnPitch: CGFloat = 122
    static let rowPitch: CGFloat = 95
    /// Wide labels push their neighbors away once the gap is down to this.
    static let columnGap: CGFloat = 66
    static let rowGap: CGFloat = 60
    static let shortestArrow: CGFloat = 30
    /// How much closer together everything is on a board that would otherwise be too small to read.
    static let tightPitch: CGFloat = 0.38
    static let tightestArrow: CGFloat = 20.2
    static let tightSwing: CGFloat = 0.65
    /// Room to the left of and above the middle of the first object, kept free from the start for what may go there.
    static let leadingRoom: CGFloat = 38
    static let topRoom: CGFloat = 37
    /// Between the title and the top of a diagram that has stopped growing.
    static let headroom: CGFloat = 8

    static let laneGap: CGFloat = 14
    /// How far a lane may pass beside its objects before it bows back to them.
    static let laneOverhang: CGFloat = 11.2
    static let bendRise: CGFloat = 16
    static let bendRisePart: CGFloat = 0.15
    /// How far a bent arrow starts beside the middle of its object, for each step of bend.
    static let bendShift: CGFloat = 4.8

    static let loopReach: CGFloat = 30
    static let loopFoot: CGFloat = 6.6
    static let loopWidth: CGFloat = 25

    /// How far a connecting map swings out past the rows. More on the left, where its head needs a straight end.
    static let connectingRight: CGFloat = 25
    static let connectingLeft: CGFloat = 35
    static let connectingRadius: CGFloat = 16

    static let badge: CGFloat = 10.5
    static let smallestBadge: CGFloat = 6
    /// A finished diagram grows to fill its area, up to this size of type.
    static let largestScale: CGFloat = 1.35

    /// Below this, a diagram asks for more room. Its labels would be under 12 points.
    static let readableScale: CGFloat = 0.75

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
