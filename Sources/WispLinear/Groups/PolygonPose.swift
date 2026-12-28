import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// A regular polygon on its way into one of its symmetries.
struct PolygonPose: Hashable, Sendable {
    private let count: Int
    private let steps: Int
    let isFlip: Bool

    init(_ element: Permutation, count: Int) {
        (self.count, steps) = (count, element.images[0])
        isFlip = element.images[1] != (element.images[0] + 1) % count
    }

    /// Of the first corner. A square stands on a side and the others on their tip up.
    private static func start(_ count: Int) -> Double { count == 4 ? .pi / 4 : .pi / 2 }

    /// Where a corner is before anything is done, with the middle at zero and y pointing up.
    static func home(_ corner: Int, count: Int) -> Spot { Spot(1, 0).turned(by: start(count) + 2 * .pi * Double(corner) / Double(count)) }

    /// The direction of the line that it is turned over.
    var axis: Spot { Spot(1, 0).turned(by: Self.start(count) + .pi * Double(steps) / Double(count)) }

    /// A turn turns, and a flip goes over its line, as paper does.
    func place(of corner: Int, at part: Double) -> Spot {
        let home = Self.home(corner, count: count)
        guard isFlip else { return home.turned(by: 2 * .pi * Double(steps) / Double(count) * part) }
        let across = Spot(-axis.y, axis.x)
        return axis * (home * axis).sum() + across * ((home * across).sum() * cos(.pi * part))
    }

    func marks(around middle: CGPoint, radius: CGFloat, at part: Double, _ look: Look, _ brush: Brush) -> [InkMark] {
        func point(_ spot: Spot, _ radius: CGFloat) -> CGPoint { CGPoint(x: middle.x + spot.x * radius, y: middle.y - spot.y * radius) }
        let corners = (0 ..< count).map { point(place(of: $0, at: part), radius) }
        let line = isFlip && look.showsAxis ? StageStroke.dashes([point(axis * -1, radius * 1.32), point(axis, radius * 1.32)], .thin, on: 5, off: 5, seed: "axis").map { InkMark.pen($0, brush.theme.softInk) } : []
        let dots = corners.enumerated().flatMap { index, corner -> [InkMark] in
            let color = index < 4 ? Hue.number(index, brush.theme).tint : brush.theme.card
            return [.fill(.disc(corner, look.dot + 1.3), brush.theme.ink), .fill(.disc(corner, look.dot), color)]
        }
        return [.fill(.ring(corners), look.fill), .pen(.loop(corners, StageStroke.Grip(weight: look.weight, wobble: 0.3, entry: 0.7, exit: 0.5), seed: look.seed), brush.theme.ink)] + line + dots
    }

    struct Look {
        let fill: InkColor
        let weight: CGFloat
        let dot: CGFloat
        let showsAxis: Bool
        let seed: String
    }
}

/// Every symmetry of a polygon side by side: turns above, flips below. The corners have colors, so one sees what each of them does.
struct SymmetryDrawing: WrittenDrawing {
    private enum Metrics {
        static let radius: ClosedRange<CGFloat> = 24 ... 52
        /// Between two polygons, next to their radius.
        static let air: CGFloat = 1.05
        static let name: CGFloat = 30
        static let rowGap: CGFloat = 14
    }

    let size: CGSize
    private let group: FiniteGroup
    private let count: Int
    private let radius: CGFloat
    private let cell: CGSize

    init(_ group: FiniteGroup, count: Int, in box: CGSize) {
        (self.group, self.count) = (group, count)
        let across = box.width / CGFloat(count) / (2 + Metrics.air)
        let up = ((box.height - Metrics.rowGap) / 2 - Metrics.name) / 2.7
        radius = min(across, up).clamped(to: Metrics.radius)
        cell = CGSize(width: radius * (2 + Metrics.air), height: radius * 2.7 + Metrics.name)
        size = CGSize(width: cell.width * CGFloat(count), height: cell.height * 2 + Metrics.rowGap)
    }

    func marks(around middle: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        group.elements.enumerated().flatMap { index, element -> [InkMark] in
            let (column, row) = (CGFloat(index % count), CGFloat(index / count))
            let place = CGPoint(
                x: middle.x - size.width / 2 + cell.width * (column + 0.5),
                y: middle.y - size.height / 2 + (cell.height + Metrics.rowGap) * row + radius * 1.35
            )
            let wash = (row == 0 ? brush.theme.apricot : brush.theme.lilac).tint.opacity(0.34)
            let look = PolygonPose.Look(fill: wash, weight: 2.2, dot: min(6.5, radius * 0.17), showsAxis: true, seed: "\(figure.id) \(index)")
            let name = InkShelf.words("$\(group.name(element))$", .label)
            return PolygonPose(element, count: count).marks(around: place, radius: radius, at: figure.reach, look, brush)
                + [name.mark(at: CGPoint(x: place.x, y: place.y + radius * 1.35 + Metrics.name / 2), brush.theme.ink)]
        }
    }
}
