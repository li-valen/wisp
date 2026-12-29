import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// The arrows and lines of a sketch that go from one thing to another by name. They stop at the edge of both, and an arrow bows a little to its
/// left. So the arrow back, which has its left on the other side, never lies on it.
struct Links: Sendable {
    struct Link: Sendable {
        let from: Figure?, to: Figure?
        let isLoop: Bool
    }

    private static let bow: CGFloat = 0.075
    private static let mostBow: CGFloat = 20
    private static let steps = 64
    private static let mostSteps = 700
    private static let loopRadius: CGFloat = 17
    /// An arrow shorter than this says nothing.
    private static let least: CGFloat = 26
    /// How far a short one stands beside the two things that leave no room for it between them.
    private static let aside: CGFloat = 12
    /// Outside of the paper, a line is only followed for as long as something large can reach.
    private static let around: CGFloat = 600

    private let links: [String: Link]
    private let plan: SketchPlan

    init() { (links, plan) = ([:], SketchPlan()) }

    /// Only on blank paper. An arrow on squared paper is a vector, and that ends exactly where it ends.
    init(_ reel: Reel, _ plan: SketchPlan) { (links, self.plan) = (reel.stage.kind == .sketch ? Self.links(in: reel) : [:], plan) }

    private static func links(in reel: Reel) -> [String: Link] {
        let still = reel.still
        return reel.stage.things.reduce(into: [:]) { links, thing in
            guard let ends = ends(of: thing.shape) else { return }
            let link = Link(from: ends.from.flatMap(still.figure), to: ends.to.flatMap(still.figure), isLoop: ends.from != nil && ends.from == ends.to)
            if link.from != nil || link.to != nil { links[thing.id] = link }
        }
    }

    subscript(id: String) -> Link? { links[id] }

    /// A place that is only a name is that thing. One such as `A+(1,0)` is a spot of its own.
    private static func ends(of shape: ThingShape) -> (from: String?, to: String?)? {
        switch shape {
        case let .arrow(from, to): return (from?.source, to.source)
        case let .line(places), let .path(places): return (places.first?.source, places.last?.source)
        default: return nil
        }
    }

    // MARK: - Ways

    /// The way of an arrow between two places.
    func arrow(_ from: CGPoint, _ to: CGPoint, _ link: Link, _ room: StageRoom) -> [CGPoint] {
        if link.isLoop, let body = link.to.flatMap({ Body($0, room, plan) }) { return Self.loop(over: to, top: body.top) }
        let (start, end) = ends(from, to, link, room)
        return clear(Self.bowed(start, end, room), link, start, end, room)
    }

    /// A line or a path between things that it names, as far as it is clear of them.
    func cut(_ route: [CGPoint], _ link: Link, _ room: StageRoom) -> [CGPoint] {
        guard !link.isLoop, let first = route.first, let last = route.last else { return route }
        let (start, end) = ends(first, last, link, room)
        return clear(Self.finer([start] + route.dropFirst().dropLast() + [end], room), link, start, end, room)
    }

    private func ends(_ from: CGPoint, _ to: CGPoint, _ link: Link, _ room: StageRoom) -> (CGPoint, CGPoint) {
        (middle(of: link.from, now: from, room), middle(of: link.to, now: to, room))
    }

    /// The middle of a thing on its way: where it is in the finished picture, moved by as much as its place has moved. So a line between two
    /// things goes along with them.
    private func middle(of figure: Figure?, now: CGPoint, _ room: StageRoom) -> CGPoint {
        guard let figure, let middle = Body.middle(of: figure, room, plan) else { return now }
        guard let place = figure.form.place.map(room.point) else { return middle }
        return CGPoint(x: middle.x + now.x - place.x, y: middle.y + now.y - place.y)
    }

    /// The part of a way that is clear of the things at both ends, or a short one beside them when they are too close to each other.
    private func clear(_ route: [CGPoint], _ link: Link, _ from: CGPoint, _ to: CGPoint, _ room: StageRoom) -> [CGPoint] {
        let (first, last) = (link.from.flatMap { Body($0, room, plan) }, link.to.flatMap { Body($0, room, plan) })
        let start = first.flatMap { body in route.lastIndex { !body.isClear($0, of: from) } }.map { $0 + 1 } ?? 0
        let end = last.flatMap { body in route.firstIndex { !body.isClear($0, of: to) } }.map { $0 - 1 } ?? route.count - 1
        if end > start, case let part = Array(route[start ... end]), Self.length(part) >= Self.least { return part }
        return Self.beside(from, to, [first?.frame.offsetBy(dx: from.x, dy: from.y), last?.frame.offsetBy(dx: to.x, dy: to.y)].compactMap { $0 }, room)
    }

    /// On the left of the way, as seen by the pen, so the arrow back finds its place on the other side.
    private static func beside(_ from: CGPoint, _ to: CGPoint, _ boxes: [CGRect], _ room: StageRoom) -> [CGPoint] {
        let length = max(hypot(to.x - from.x, to.y - from.y), 0.001)
        let way = length > 0.01 ? CGVector(dx: (to.x - from.x) / length, dy: (to.y - from.y) / length) : CGVector(dx: 1, dy: 0)
        let left = CGVector(dx: way.dy, dy: -way.dx), middle = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
        /// How far everything reaches on this side of the way.
        func reach(_ side: CGVector) -> CGFloat {
            boxes.flatMap { box in [(box.minX, box.minY), (box.maxX, box.minY), (box.maxX, box.maxY), (box.minX, box.maxY)] }
                .map { ($0.0 - middle.x) * side.dx + ($0.1 - middle.y) * side.dy }.max() ?? 0
        }
        func route(_ side: CGVector) -> [CGPoint] {
            let away = reach(side) + aside
            return (0 ... 12).map { step in
                let along = (CGFloat(step) / 12 - 0.5) * least
                return CGPoint(x: middle.x + side.dx * away + way.dx * along, y: middle.y + side.dy * away + way.dy * along)
            }
        }
        let first = route(left)
        return first.allSatisfy(room.reach.contains) ? first : route(CGVector(dx: -left.dx, dy: -left.dy))
    }

    private static func length(_ route: [CGPoint]) -> CGFloat { zip(route, route.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }

    /// With places close enough together to be cut anywhere.
    private static func finer(_ route: [CGPoint], _ room: StageRoom) -> [CGPoint] {
        let box = room.reach.insetBy(dx: -around, dy: -around)
        return zip(route, route.dropFirst()).reduce(into: Array(route.prefix(1))) { points, side in
            guard let (from, to) = StageRoom.part(from: side.0, to: side.1, in: box) else { return points.append(side.1) }
            let count = max(1, min(mostSteps, Int(hypot(to.x - from.x, to.y - from.y) / 3)))
            points += (0 ... count).map { step in
                let part = CGFloat(step) / CGFloat(count)
                return CGPoint(x: from.x + (to.x - from.x) * part, y: from.y + (to.y - from.y) * part)
            } + (to == side.1 ? [] : [side.1])
        }
    }

    private static func bowed(_ from: CGPoint, _ to: CGPoint, _ room: StageRoom) -> [CGPoint] {
        let way = CGVector(dx: to.x - from.x, dy: to.y - from.y)
        let length = max(hypot(way.dx, way.dy), 0.001)
        // One that leaves the paper for good is straight.
        guard length < CGFloat(mostSteps) * 3 else { return finer([from, to], room) }
        let bow = min(length * bow, mostBow) * 2 / length
        let over = CGPoint(x: (from.x + to.x) / 2 + way.dy * bow, y: (from.y + to.y) / 2 - way.dx * bow)
        // Fine enough that its ends stop close to the edge of a thing.
        let steps = max(steps, Int(length / 3))
        return (0 ... steps).map { step in
            let part = CGFloat(step) / CGFloat(steps), rest = 1 - part
            return CGPoint(
                x: from.x * rest * rest + 2 * over.x * part * rest + to.x * part * part, y: from.y * rest * rest + 2 * over.y * part * rest + to.y * part * part
            )
        }
    }

    /// Up from a thing, around, and back to it.
    private static func loop(over place: CGPoint, top: CGFloat) -> [CGPoint] {
        let middle = CGPoint(x: place.x, y: place.y - top - loopRadius * 0.7)
        return (0 ... steps).map { step in
            let turn = (130 + 280 * CGFloat(step) / CGFloat(steps)) * .pi / 180
            return CGPoint(x: middle.x + loopRadius * cos(turn), y: middle.y + loopRadius * sin(turn))
        }
    }
}
