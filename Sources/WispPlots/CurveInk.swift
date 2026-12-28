import CoreGraphics
import WispCanvas
import WispVisuals

/// Curves and points with the pen of the board.
struct CurveInk {
    private enum Metrics {
        static let ring: CGFloat = 3.7
        static let stop: CGFloat = 3.9
        static let dot: CGFloat = 5
        /// Bare paper around a point, so that it stands out from the curve it is on.
        static let rim: CGFloat = 1.6
        static let faintWeight: CGFloat = 2
    }

    private let figure: Figure
    private let brush: Brush

    init(_ figure: Figure, _ brush: Brush) { (self.figure, self.brush) = (figure, brush) }

    func marks(_ curve: TracedCurve) -> [InkMark] {
        let isWhole = curve.isClosed
        let grip = StageStroke.Grip(
            weight: figure.isFaint ? Metrics.faintWeight : StageStroke.Grip.steady.weight, wobble: StageStroke.Grip.steady.wobble,
            entry: isWhole ? 1 : 0.85, exit: isWhole ? 1 : 0.8
        )
        let ink = brush.ink(figure)
        // The little rings come when the pen is through.
        let marked = max(0, min(1, figure.reach * 10 - 9))
        let rings = marked > 0 ? curve.rings.flatMap { ring($0, ink) } + curve.stops.map { .fill(Self.disc($0, Metrics.stop), ink) } : []
        return strokes(curve.pieces.flatMap(brush.room.visible), grip) + rings.map { $0.faded(marked) }
    }

    /// The pieces of one line, drawn one after the other as the pen comes along.
    private func strokes(_ routes: [[CGPoint]], _ grip: StageStroke.Grip) -> [InkMark] {
        let ink = brush.ink(figure)
        let parts = Self.parts(of: routes, reach: figure.reach)
        return zip(routes, parts).filter { $1 > 0 }.flatMap { route, part -> [InkMark] in
            guard figure.isDashed else { return [.pen(.line(route, grip, seed: figure.id), ink, upTo: part)] }
            let dashes = StageStroke.dashes(route, grip, seed: figure.id)
            return dashes.prefix(Int((Double(dashes.count) * part).rounded(.up))).map { .pen($0, ink) }
        }
    }

    /// How much of each route there is when the pen has done a part of all of them.
    static func parts(of routes: [[CGPoint]], reach: Double) -> [Double] {
        guard reach < 1 else { return routes.map { _ in 1 } }
        let lengths = routes.map { route in zip(route, route.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) } }
        let done = lengths.reduce(0, +) * reach
        return lengths.indices.map { index in max(0, min(1, (done - lengths[..<index].reduce(0, +)) / max(lengths[index], 1e-9))) }
    }

    // MARK: - Points

    /// A faint or a dashed one is a ring: a point that is left out, or an end that does not belong to its curve.
    func dot(_ spot: Spot) -> [InkMark] {
        let place = brush.room.point(spot)
        guard brush.room.reach.contains(place) else { return [] }
        if figure.isDashed || figure.isFaint { return ring(place, brush.nameInk(figure)) }
        let color = figure.tint == .ink ? brush.ink(figure) : brush.marker(figure.tint).tint
        let rim = InkMark.fill(Self.disc(place, Metrics.dot + Metrics.rim), brush.theme.paper)
        guard figure.tint != .ink else { return [rim, .fill(Self.disc(place, Metrics.dot), color, around: [place])] }
        // A light marker needs an edge to be seen on cream.
        return [rim, .fill(Self.disc(place, Metrics.dot + 0.4), brush.ink(figure), around: [place]), .fill(Self.disc(place, Metrics.dot - 1), color)]
    }

    /// Many points as two marks. The closer together they are, the smaller, and the pen sets one after the other.
    func dots(_ spots: [Spot]) -> [InkMark] {
        let places = brush.room.points(spots)
        let gap = zip(places, places.dropFirst()).map { $0.distance(to: $1) }.min() ?? .infinity
        let radius = max(1.6, min(Metrics.dot - 0.6, gap * 0.34))
        let shown = places.prefix(Int((Double(places.count) * figure.reach).rounded(.up))).filter(brush.room.reach.contains)
        guard !shown.isEmpty else { return [] }
        let (rims, dots) = (CGMutablePath(), CGMutablePath())
        for place in shown {
            rims.addEllipse(in: Self.box(place, radius + Metrics.rim * 0.7))
            dots.addEllipse(in: Self.box(place, radius))
        }
        return [.fill(rims, brush.theme.paper), .fill(dots, brush.ink(figure), around: Array(shown))]
    }

    private func ring(_ place: CGPoint, _ ink: InkColor) -> [InkMark] {
        let edge = CGPath(ellipseIn: Self.box(place, Metrics.ring), transform: nil)
            .copy(strokingWithWidth: 1.7, lineCap: .round, lineJoin: .round, miterLimit: 1)
        return [.fill(Self.disc(place, Metrics.ring), brush.theme.paper), .fill(edge, ink)]
    }

    static func disc(_ center: CGPoint, _ radius: CGFloat) -> CGPath { CGPath(ellipseIn: box(center, radius), transform: nil) }

    private static func box(_ center: CGPoint, _ radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }
}
