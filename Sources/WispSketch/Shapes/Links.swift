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
    private static let loopRadius: CGFloat = 17

    private let links: [String: Link]

    init() { links = [:] }

    /// Only on blank paper. An arrow on squared paper is a vector, and that ends exactly where it ends.
    init(_ reel: Reel) { links = reel.stage.kind == .sketch ? Self.links(in: reel) : [:] }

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
    static func arrow(_ from: CGPoint, _ to: CGPoint, _ link: Link, _ room: StageRoom) -> [CGPoint] {
        if link.isLoop, let body = link.to.flatMap({ Body($0, room) }) { return loop(over: to, top: body.top) }
        return cut(bowed(from, to), link, from, to, room)
    }

    /// The part of a way that is clear of the things at both ends. All of it, if they leave no room.
    static func cut(_ route: [CGPoint], _ link: Link, _ from: CGPoint, _ to: CGPoint, _ room: StageRoom) -> [CGPoint] {
        let (first, last) = (link.from.flatMap { Body($0, room) }, link.to.flatMap { Body($0, room) })
        let start = first.flatMap { body in route.lastIndex { !body.isClear($0, of: from) } }.map { $0 + 1 } ?? 0
        let end = last.flatMap { body in route.firstIndex { !body.isClear($0, of: to) } }.map { $0 - 1 } ?? route.count - 1
        guard end - start > 3 else { return route }
        return Array(route[start ... end])
    }

    private static func bowed(_ from: CGPoint, _ to: CGPoint) -> [CGPoint] {
        let way = CGVector(dx: to.x - from.x, dy: to.y - from.y)
        let length = max(hypot(way.dx, way.dy), 0.001)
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
