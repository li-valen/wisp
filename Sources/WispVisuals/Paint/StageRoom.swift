import CoreGraphics
import WispCanvas

/// Where the numbers of a stage are on its paper. Made once for a stage and the same at every moment.
public struct StageRoom: Equatable, Sendable {
    /// The usual sheets. They never grow, shrink or move with what is on them.
    public static func paper(for kind: StageKind) -> CGSize { kind == .plot ? CGSize(width: 640, height: 470) : CGSize(width: 640, height: 500) }

    public let page: InkPage
    public let kind: StageKind
    /// What can be seen, which is at least what was asked for.
    public let x: ClosedRange<Double>, y: ClosedRange<Double>
    /// Points for one step across and one step up.
    public let scale: CGSize

    public var area: CGRect { page.area }

    public init(_ stage: Stage, view: StageView, paper: CGSize) {
        page = InkPage(size: paper, title: stage.title)
        kind = stage.kind
        let area = page.area
        func size(_ range: ClosedRange<Double>) -> Double { max(range.upperBound - range.lowerBound, 1e-9) }
        let (across, up) = (area.width / size(view.x), area.height / size(view.y))
        scale = stage.kind.isTrueToScale ? CGSize(width: min(across, up), height: min(across, up)) : CGSize(width: across, height: up)
        func widened(_ range: ClosedRange<Double>, _ points: CGFloat, _ scale: CGFloat) -> ClosedRange<Double> {
            let (middle, half) = ((range.lowerBound + range.upperBound) / 2, points / scale / 2)
            return middle - half ... middle + half
        }
        x = widened(view.x, area.width, scale.width)
        y = widened(view.y, area.height, scale.height)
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
