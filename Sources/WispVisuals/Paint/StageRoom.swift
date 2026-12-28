import CoreGraphics
import WispCanvas

/// Where the numbers of a stage are on its paper. Made once for a stage and the same at every moment.
public struct StageRoom: Equatable, Sendable {
    /// The usual sheets. They never grow, shrink or move with what is on them.
    public static func paper(for kind: StageKind) -> CGSize { kind == .plot ? CGSize(width: 640, height: 470) : CGSize(width: 640, height: 500) }

    public let page: InkPage
    public let kind: StageKind
    /// What was asked for.
    public let view: StageView
    /// What can be seen, which is at least that.
    public let x: ClosedRange<Double>, y: ClosedRange<Double>
    /// Points for one step across and one step up.
    public let scale: CGSize
    /// Where the picture is. A plot leaves room beside it for the numbers of an axis that runs along its edge.
    public let area: CGRect

    /// Points beside the y axis and under the x axis that their numbers need.
    private static let gutter = CGSize(width: 34, height: 20)
    /// Units on a plot that differ by less than this become the same, and a circle is round. The second one is for views that look like geometry:
    /// as high as wide, or with as much below zero as above. The third is for a plot with a circle, a triangle or an angle on it. Beyond that, the
    /// numbers have nothing to do with each other, and the picture would be a thin strip.
    private static let alike = 1.2, alikeInGeometry = 2.0, alikeWithShapes = 3.0

    /// Between the numbers of one plot and the top of the next.
    private static let gap: CGFloat = 22

    /// `isBelow` asks for the second plot of the board. Both have the same x, so what belongs together stands on one line.
    public init(_ stage: Stage, view: StageView, paper: CGSize, isBelow: Bool = false) {
        page = InkPage(size: paper, title: stage.title)
        kind = stage.kind
        let isPair = view.below != nil
        let view = StageView(x: view.x, y: isBelow ? view.below ?? view.y : view.y)
        self.view = view
        let sheet = isPair ? Self.half(of: page.area, isBelow: isBelow) : page.area
        let area = stage.kind == .plot ? Self.area(in: sheet, for: view) : sheet
        self.area = area
        func size(_ range: ClosedRange<Double>) -> Double { max(range.upperBound - range.lowerBound, .leastNormalMagnitude) }
        let (across, up) = (area.width / size(view.x), area.height / size(view.y))
        let isGeometry = abs(size(view.x) - size(view.y)) < 1e-6 * size(view.x) || abs(view.y.lowerBound + view.y.upperBound) < 1e-6 * size(view.y)
        let limit = stage.hasTrueUnits ? Self.alikeWithShapes : isGeometry ? Self.alikeInGeometry : Self.alike
        let isAlike = stage.kind.isTrueToScale || !isPair && max(across, up) < min(across, up) * limit
        scale = isAlike ? CGSize(width: min(across, up), height: min(across, up)) : CGSize(width: across, height: up)
        func widened(_ range: ClosedRange<Double>, _ points: CGFloat, _ scale: CGFloat) -> ClosedRange<Double> {
            let (middle, half) = ((range.lowerBound + range.upperBound) / 2, points / scale / 2)
            return middle - half ... middle + half
        }
        x = widened(view.x, area.width, scale.width)
        y = widened(view.y, area.height, scale.height)
    }

    private static func half(of area: CGRect, isBelow: Bool) -> CGRect {
        let height = (area.height - gap) / 2
        return CGRect(x: area.minX, y: isBelow ? area.maxY - height : area.minY, width: area.width, height: height)
    }

    private static func area(in area: CGRect, for view: StageView) -> CGRect {
        /// What is still missing before the axis, which runs along the start when its zero cannot be seen.
        func missing(_ range: ClosedRange<Double>, _ length: CGFloat, _ needed: CGFloat) -> CGFloat {
            let part = range.contains(0) ? -range.lowerBound / (range.upperBound - range.lowerBound) : 0
            return part < 1 ? max(0, (needed - part * length) / (1 - part)) : 0
        }
        let (left, below) = (missing(view.x, area.width, gutter.width), missing(view.y, area.height, gutter.height))
        return CGRect(x: area.minX + left, y: area.minY, width: area.width - left, height: area.height - below)
    }

    /// Far outside of the paper, a point comes closer along its line from the middle of the picture. From here nobody can tell the difference, and no
    /// line is ever longer than CoreGraphics can work with. Without a value it is no point.
    public func point(_ spot: Spot) -> CGPoint {
        let point = CGPoint(x: area.minX + (spot.x - x.lowerBound) * scale.width, y: area.maxY - (spot.y - y.lowerBound) * scale.height)
        let far = max(abs(point.x - area.midX), abs(point.y - area.midY))
        if far <= Self.farthest { return point }
        guard far.isFinite else { return CGPoint(x: CGFloat.nan, y: .nan) }
        let part = Self.farthest / far
        return CGPoint(x: area.midX + (point.x - area.midX) * part, y: area.midY + (point.y - area.midY) * part)
    }

    /// So far that a tenth of a point can still be told apart. A number on an axis may be measured from a zero that is a million steps away.
    private static let farthest: CGFloat = 1e14

    public func points(_ spots: [Spot]) -> [CGPoint] { spots.map(point) }

    public func spot(_ point: CGPoint) -> Spot {
        Spot(x.lowerBound + (point.x - area.minX) / scale.width, y.lowerBound + (area.maxY - point.y) / scale.height)
    }

    public func shows(_ spot: Spot) -> Bool { x.contains(spot.x) && y.contains(spot.y) }
}
