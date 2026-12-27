import CoreGraphics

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
