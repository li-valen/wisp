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
    /// as high as wide, or with as much below zero as above.
    private static let alike = 1.2, alikeInGeometry = 2.0

    public init(_ stage: Stage, view: StageView, paper: CGSize) {
        page = InkPage(size: paper, title: stage.title)
        (kind, self.view) = (stage.kind, view)
        let area = stage.kind == .plot ? Self.area(in: page.area, for: view) : page.area
        self.area = area
        func size(_ range: ClosedRange<Double>) -> Double { max(range.upperBound - range.lowerBound, 1e-9) }
        let (across, up) = (area.width / size(view.x), area.height / size(view.y))
        let isGeometry = abs(size(view.x) - size(view.y)) < 1e-6 * size(view.x) || abs(view.y.lowerBound + view.y.upperBound) < 1e-6 * size(view.y)
        let isAlike = stage.kind.isTrueToScale || max(across, up) < min(across, up) * (isGeometry ? Self.alikeInGeometry : Self.alike)
        scale = isAlike ? CGSize(width: min(across, up), height: min(across, up)) : CGSize(width: across, height: up)
        func widened(_ range: ClosedRange<Double>, _ points: CGFloat, _ scale: CGFloat) -> ClosedRange<Double> {
            let (middle, half) = ((range.lowerBound + range.upperBound) / 2, points / scale / 2)
            return middle - half ... middle + half
        }
        x = widened(view.x, area.width, scale.width)
        y = widened(view.y, area.height, scale.height)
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

    public func point(_ spot: Spot) -> CGPoint {
        CGPoint(x: area.minX + (spot.x - x.lowerBound) * scale.width, y: area.maxY - (spot.y - y.lowerBound) * scale.height)
    }

    public func points(_ spots: [Spot]) -> [CGPoint] { spots.map(point) }

    public func spot(_ point: CGPoint) -> Spot {
        Spot(x.lowerBound + (point.x - area.minX) / scale.width, y.lowerBound + (area.maxY - point.y) / scale.height)
    }

    public func shows(_ spot: Spot) -> Bool { x.contains(spot.x) && y.contains(spot.y) }
}
