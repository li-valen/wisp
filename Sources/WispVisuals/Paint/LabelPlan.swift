import CoreGraphics
import WispCanvas

/// Where every name on a stage stands: which spot of its thing, and on which side of it.
///
/// It is chosen once, for the finished picture, and kept at every moment of the play. So a name travels with its thing and never
/// jumps to the other side of it.
struct LabelPlan: Sendable {
    struct Seat: Equatable, Sendable {
        /// The number of the spot among `labelSpots`.
        let spot: Int
        /// The way from the spot to the middle of the name, in points.
        let way: CGVector
    }

    enum Kind {
        /// Words that stand on their own are where they were put.
        case fixed
        /// In the middle of a shape if there is room, and next to it if not.
        case inside
        case beside
    }

    private static let gap: CGFloat = 8
    private static let sides: [CGVector] = [
        CGVector(dx: 1, dy: -1), CGVector(dx: -1, dy: -1), CGVector(dx: 1, dy: 1), CGVector(dx: -1, dy: 1),
        CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: 1),
    ]
    private static let mostSpots = 6

    private(set) var seats: [String: Seat] = [:]
    /// The names that were placed, in points.
    private(set) var frames: [CGRect] = []

    /// `ink` is where the lines of the finished picture run. `taken` is what no name may cover.
    init(_ names: [(id: String, size: CGSize, spots: [CGPoint], seat: Kind)], ink: [CGPoint], taken: [CGRect], in area: CGRect) {
        frames = taken
        for name in names {
            let middle = name.spots.isEmpty || name.seat == .beside ? [] : [Seat(spot: 0, way: .zero)]
            let options = middle + (name.seat == .fixed ? [] : Self.around(name.spots, name.size))
            let best = options.enumerated().map { rank, seat -> (seat: Seat, frame: CGRect, cost: CGFloat) in
                let frame = Self.frame(name.spots[seat.spot], seat.way, name.size)
                return (seat, frame, cost(of: frame, ink, area) + CGFloat(rank) * 0.35)
            }.min { $0.cost < $1.cost }
            guard let best else { continue }
            seats[name.id] = best.seat
            frames.append(best.frame)
        }
    }

    static func frame(_ spot: CGPoint, _ way: CGVector, _ size: CGSize) -> CGRect {
        CGRect(x: spot.x + way.dx - size.width / 2, y: spot.y + way.dy - size.height / 2, width: size.width, height: size.height)
    }

    private static func around(_ spots: [CGPoint], _ size: CGSize) -> [Seat] {
        spots.prefix(mostSpots).indices.filter { spots[$0].x.isFinite && spots[$0].y.isFinite }.flatMap { spot in
            sides.map { side in
                let isCorner = side.dx != 0 && side.dy != 0
                let gap = isCorner ? gap * 0.6 : gap
                return Seat(spot: spot, way: CGVector(dx: side.dx * (size.width / 2 + gap), dy: side.dy * (size.height / 2 + (isCorner ? gap * 0.3 : gap * 0.6))))
            }
        }
    }

    private func cost(of frame: CGRect, _ ink: [CGPoint], _ area: CGRect) -> CGFloat {
        func size(_ rect: CGRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }
        let covered = frames.reduce(0) { $0 + size($1.insetBy(dx: -4, dy: -2).intersection(frame)) }
        let outside = size(frame) - size(frame.intersection(area.insetBy(dx: -8, dy: -8)))
        let inner = frame.insetBy(dx: -1, dy: 2)
        let crossed = ink.reduce(0) { $0 + (inner.contains($1) ? 1 : 0) }
        return covered * 2 + outside * 4 + CGFloat(crossed) * 2
    }
}

public extension StageForm {
    /// Where the name of the thing may stand next to it, best first. The same spots in the same order at every moment.
    func labelSpots(in room: StageRoom) -> [Spot] {
        switch self {
        case let .dot(spot), let .text(spot), let .stamp(_, spot, _, _): return [spot]
        case let .arrow(from, to): return [to, from.mixed(with: to, by: 0.6)]
        case let .line(spots): return zip(spots, spots.dropFirst()).map { $0.mixed(with: $1, by: 0.5) } + spots.suffix(1)
        case let .path(spots), let .outline(spots, false): return [0.95, 0.7, 0.4, 0.1].map { spots[Int(Double(spots.count - 1) * $0)] }
        case let .polygon(spots), let .blob(spots), let .outline(spots, true):
            return (place.map { [$0] } ?? []) + zip(spots, spots.dropFirst() + spots.prefix(1)).map { $0.mixed(with: $1, by: 0.5) }.prefix(5)
        case let .oval(center, _, _): return corners + [center]
        case let .angle(first, corner, last):
            let way = (first - corner) / max((first - corner).length, 1e-9) + (last - corner) / max((last - corner).length, 1e-9)
            return [corner + way * 0.35, corner]
        case let .graph(graph): return Self.spots(on: graph, in: room)
        case let .trail(trail): return [0.12, 0.35, 0.6, 0.85].map { trail.spot(at: trail.from + (trail.to - trail.from) * $0) }
        case let .area(top, bottom):
            let (from, to) = (top.from ?? 0, top.to ?? 0)
            return [0.5, 0.35, 0.65].map { part in
                let x = from + (to - from) * part
                return Spot(x, (top.height(at: x) + (bottom?.height(at: x) ?? 0)) / 2)
            }
        case let .bars(bars): return bars.isEmpty ? [] : [bars[bars.count / 2]].map { Spot(($0.from + $0.to) / 2, $0.height) }
        case let .plane(map): return [map(Spot(1, 1)), map(Spot(2, 1))]
        case let .span(along):
            guard along.length > 1e-9 else { return [.origin] }
            let far = min(room.x.upperBound / max(abs(along.x), 1e-9), room.y.upperBound / max(abs(along.y), 1e-9))
            return [along * far * 0.85, along * far * -0.85]
        case .number, .contour, .field: return []
        }
    }

    /// Near the right end first, where a curve is read last. Where it is off the paper, it comes later.
    private static func spots(on graph: Graph, in room: StageRoom) -> [Spot] {
        let (from, to) = (max(graph.from ?? room.x.lowerBound, room.x.lowerBound), min(graph.to ?? room.x.upperBound, room.x.upperBound))
        return [0.9, 0.78, 0.66, 0.1, 0.25, 0.5].map { part in
            let x = from + (to - from) * part
            return graph.placement(Spot(x, graph.height(at: x)))
        }
    }
}
