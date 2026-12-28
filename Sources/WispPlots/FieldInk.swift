import CoreGraphics
import WispCanvas
import WispVisuals

/// A field of arrows at even places. The longest are as long as there is room, and all others are drawn to the same scale.
struct FieldInk {
    private enum Metrics {
        static let spacing: CGFloat = 42
        /// The longest arrow, as a part of the way to the next one.
        static let longest: CGFloat = 0.86
        /// A few arrows may be longer than the scale allows, so that one near a pole does not make all others vanish.
        static let share = 0.92
        static let shortest: CGFloat = 2.4
        static let shaft = StageStroke.Grip(weight: 1.6, wobble: 0.2, entry: 0.7, exit: 1)
        static let head: CGFloat = 6
        static let width: CGFloat = 5.4
        static let nothing: CGFloat = 1.4
        /// A field is what other things lie in, so it stays behind them.
        static let strength = 0.68
    }

    private let figure: Figure
    private let brush: Brush
    private let ink: InkColor

    init(_ figure: Figure, _ brush: Brush) {
        (self.figure, self.brush) = (figure, brush)
        ink = figure.isFaint ? brush.ink(figure) : brush.theme.paper.mixed(with: brush.ink(figure), by: Metrics.strength)
    }

    func marks(_ across: SpotFormula, _ up: SpotFormula) -> [InkMark] {
        let ways = Self.places(in: brush.room).compactMap { place -> (place: CGPoint, way: CGVector)? in
            let spot = brush.room.spot(place)
            let way = Spot(across.value(at: spot), up.value(at: spot))
            guard way.isFinite else { return nil }
            // As it runs on this paper, where across and up may have scales of their own.
            return (place, CGVector(dx: way.x * brush.room.scale.width, dy: -way.y * brush.room.scale.height))
        }
        let lengths = ways.map { hypot($0.way.dx, $0.way.dy) }.sorted()
        guard let top = lengths.last, top > 0 else { return ways.map { nothing($0.place) } }
        let full = max(lengths[Int(Double(lengths.count - 1) * Metrics.share)], top * 0.02)
        return ways.flatMap { place, way -> [InkMark] in
            let length = hypot(way.dx, way.dy), size = min(1, length / full) * Metrics.spacing * Metrics.longest * figure.reach
            guard size > Metrics.shortest else { return [nothing(place)] }
            return arrow(place, CGVector(dx: way.dx / length, dy: way.dy / length), size)
        }
    }

    /// Around the middle of the paper, half a step beside the axes where those can be seen, so that no arrow lies on them.
    static func places(in room: StageRoom) -> [CGPoint] {
        let (area, zero, step) = (room.area, room.point(.origin), Metrics.spacing)
        func row(_ from: CGFloat, _ to: CGFloat, _ axis: CGFloat) -> [CGFloat] {
            let middle = (from...to).contains(axis) ? axis : (from + to) / 2
            let first = ((from + step / 2 - middle) / step - 0.5).rounded(.up)
            return Array(stride(from: middle + (first + 0.5) * step, through: to - step / 2 + 0.01, by: step))
        }
        let columns = row(area.minX, area.maxX, zero.x)
        return row(area.minY, area.maxY, zero.y).flatMap { y in columns.map { CGPoint(x: $0, y: y) } }
    }

    private func nothing(_ place: CGPoint) -> InkMark { .fill(CurveInk.disc(place, Metrics.nothing), ink) }

    /// Its middle is at the place, so that long arrows spread evenly.
    private func arrow(_ place: CGPoint, _ way: CGVector, _ size: CGFloat) -> [InkMark] {
        let tip = CGPoint(x: place.x + way.dx * size / 2, y: place.y + way.dy * size / 2)
        let tail = CGPoint(x: place.x - way.dx * size / 2, y: place.y - way.dy * size / 2)
        let head = min(Metrics.head, size * 0.6), wing = head / Metrics.head * Metrics.width / 2
        let back = CGPoint(x: tip.x - way.dx * head, y: tip.y - way.dy * head)
        let path = CGMutablePath()
        path.addLines(between: [tip, CGPoint(x: back.x - way.dy * wing, y: back.y + way.dx * wing), CGPoint(x: back.x + way.dy * wing, y: back.y - way.dx * wing)])
        path.closeSubpath()
        return [.pen(.line([tail, back], Metrics.shaft, seed: figure.id), ink), .fill(path, ink)]
    }
}
