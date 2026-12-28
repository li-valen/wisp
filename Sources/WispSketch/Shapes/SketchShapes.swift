import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// Free shapes in ink: open lines, closed shapes with a wash, angles and dots.
struct SketchShapes {
    let figure: Figure
    let brush: Brush

    private enum Size {
        static let head: CGFloat = 13
        /// As broad as a vector.
        static let arrow: CGFloat = 2.8
        static let arc: CGFloat = 27
        static let square: CGFloat = 14
        /// As a part of the shorter leg.
        static let share: CGFloat = 0.55
        static let ghost = 0.45
    }

    private var room: StageRoom { brush.room }

    /// The outline of a closed form, in points.
    static func ring(_ form: StageForm, _ room: StageRoom) -> [CGPoint] {
        switch form {
        case let .polygon(spots), let .outline(spots, true): return room.points(spots)
        case let .blob(spots): return room.points(Outline.smooth(spots, isClosed: true))
        case .oval: return room.points(Outline.ring(form))
        default: return []
        }
    }

    // MARK: - Lines

    func open(_ route: [CGPoint]) -> [InkMark] { room.visible(route).flatMap { brush.line($0, figure) } }

    func arrow(_ route: [CGPoint]) -> [InkMark] {
        guard let tip = route.last, route.count > 1 else { return [] }
        let length = zip(route, route.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        // The head sits on the last bit of the line, not on the way from its start.
        let back = route.last { hypot($0.x - tip.x, $0.y - tip.y) > Size.head * 0.8 } ?? route[0]
        let isDone = figure.reach > 0.9 && room.reach.contains(tip)
        let head = isDone ? StageStroke.head(at: tip, from: back, length: min(Size.head, length * 0.45)) : []
        let grip = StageStroke.Grip(weight: Size.arrow, wobble: 0.35)
        return room.visible(route).flatMap { brush.line($0, figure, grip, color: brush.arrowInk(figure)) } + head.map { .pen($0, brush.arrowInk(figure)) }
    }

    // MARK: - Closed

    /// In a color it gets a wash. In plain ink it is only a line.
    func closed(_ ring: [CGPoint]) -> [InkMark] {
        let isWhole = ring.allSatisfy(room.reach.contains)
        let inside = isWhole ? ring : room.visible(ring: ring)
        guard inside.count > 2 else { return [] }
        let strength = figure.reach * (figure.isDashed ? Size.ghost : 1)
        let wash = figure.tint == .ink ? [] : [InkMark.fill(CGPath.ring(inside), brush.wash(figure)).faded(strength)]
        guard isWhole, !figure.isDashed else { return wash + open(ring + ring.prefix(1)) }
        let grip = StageStroke.Grip(weight: 2.3, wobble: 0.6, entry: 0.55, exit: 0.4)
        return wash + [.pen(.loop(ring, grip, seed: figure.id), brush.ink(figure), upTo: figure.reach)]
    }

    func dot(_ point: CGPoint) -> [InkMark] {
        guard room.reach.contains(point) else { return [] }
        let radius = Body.dotRadius
        let disc = InkMark.fill(CGPath(ellipseIn: CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2), transform: nil), dotInk)
        guard figure.tint != .ink else { return [disc] }
        let ring = (0 ..< 20).map { step -> CGPoint in
            let turn = CGFloat(step) / 20 * 2 * .pi
            return CGPoint(x: point.x + cos(turn) * radius, y: point.y + sin(turn) * radius)
        }
        return [disc, .pen(.loop(ring, StageStroke.Grip(weight: 1.6, wobble: 0, entry: 0.8, exit: 0.7, taper: 4), seed: figure.id), brush.ink(figure))]
    }

    private var dotInk: InkColor {
        guard figure.tint != .ink else { return brush.ink(figure) }
        let tint = brush.marker(figure.tint).tint
        return figure.isFaint ? brush.theme.paper.mixed(with: tint, by: 0.42) : tint
    }

    // MARK: - Angles

    /// An arc, or a small square in a right angle. `slack` is how far from 90 degrees still counts as right.
    func angle(_ first: CGPoint, _ corner: CGPoint, _ last: CGPoint, slack: Double) -> [InkMark] {
        guard let opening = Opening(first, corner, last) else { return [] }
        let isRight = abs(abs(opening.turn) - .pi / 2) < slack * .pi / 180
        let route = isRight ? opening.square(Size.square) : opening.arc(opening.radius(Size.arc))
        let isSeen = (route + [corner]).allSatisfy(room.reach.contains)
        let wash = isSeen ? [InkMark.fill(CGPath.ring(route + [corner]), brush.wash(figure)).faded(figure.reach)] : []
        return wash + room.visible(route).flatMap { brush.line($0, figure, StageStroke.Grip(weight: 1.9, wobble: 0.3)) }
    }

    /// Where the name of an angle stands: in its opening, a little further out than the arc.
    static func anglePlaces(_ first: CGPoint, _ corner: CGPoint, _ last: CGPoint, _ names: NameSpots) -> [CGPoint] {
        guard let opening = Opening(first, corner, last) else { return [corner] }
        let way = CGVector(dx: cos(opening.start + opening.turn / 2), dy: sin(opening.start + opening.turn / 2))
        return [5, 16, 30].map { air in
            let radius = opening.radius(Size.arc)
            return names.beside(CGPoint(x: corner.x + way.dx * radius, y: corner.y + way.dy * radius), toward: way, air: air)
        }
    }

    private struct Opening {
        let corner: CGPoint
        let start: CGFloat, turn: CGFloat, leg: CGFloat

        /// Nil when one of its legs has no length.
        init?(_ first: CGPoint, _ corner: CGPoint, _ last: CGPoint) {
            func way(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - corner.x, y: point.y - corner.y) }
            let (one, two) = (way(first), way(last))
            leg = min(hypot(one.x, one.y), hypot(two.x, two.y))
            guard leg > 1 else { return nil }
            self.corner = corner
            start = atan2(one.y, one.x)
            turn = remainder(atan2(two.y, two.x) - start, 2 * .pi)
        }

        /// A narrow one gets a wider arc, or nobody could see it.
        func radius(_ usual: CGFloat) -> CGFloat { min(usual * max(1, min(1.9, 0.6 / max(abs(turn), 0.01))), leg * Size.share) }

        func arc(_ radius: CGFloat) -> [CGPoint] { (0 ... 24).map { at(radius, start + turn * CGFloat($0) / 24) } }

        func square(_ side: CGFloat) -> [CGPoint] {
            let side = min(side, leg * 0.4)
            return [at(side, start), at(side * 2.0.squareRoot(), start + turn / 2), at(side, start + turn)]
        }

        private func at(_ radius: CGFloat, _ angle: CGFloat) -> CGPoint { CGPoint(x: corner.x + radius * cos(angle), y: corner.y + radius * sin(angle)) }
    }
}
