import CoreGraphics
import Foundation
import WispVisuals

/// The lines that stamps are made of. Every stamp is drawn in a box that is 100 high, with y pointing down.
enum Route {
    typealias Pair = (Double, Double)

    /// Straight from corner to corner.
    static func corners(_ places: [Pair]) -> [Spot] { places.map { Spot($0.0, $0.1) } }

    /// Smooth through all places.
    static func smooth(_ places: [Pair]) -> [Spot] { Outline.smooth(corners(places), isClosed: false) }

    /// Smooth through all places and closed.
    static func loop(_ places: [Pair]) -> [Spot] { Outline.smooth(corners(places), isClosed: true) }

    static func round(_ x: Double, _ y: Double, _ across: Double, _ up: Double? = nil) -> [Spot] {
        let count = across < 4 ? 14 : 44
        return Array(arc(x, y, across, up ?? across, 0, 360, count: count).dropLast())
    }

    /// Part of an oval. Degrees run clockwise from the right, so 90 is the bottom.
    static func arc(_ x: Double, _ y: Double, _ across: Double, _ up: Double, _ from: Double, _ to: Double, count: Int = 24) -> [Spot] {
        (0 ... count).map { step in
            let turn = (from + (to - from) * Double(step) / Double(count)) * .pi / 180
            return Spot(x + across * cos(turn), y + up * sin(turn))
        }
    }

    static func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ corner: Double = 0) -> [Spot] {
        soft([(x, y), (x + width, y), (x + width, y + height), (x, y + height)], corner)
    }

    /// A closed shape with straight sides and rounded corners.
    static func soft(_ places: [Pair], _ corner: Double) -> [Spot] {
        let ring = corners(places)
        guard corner > 0 else { return ring }
        return ring.indices.flatMap { index -> [Spot] in
            let (before, here, after) = (ring[(index + ring.count - 1) % ring.count], ring[index], ring[(index + 1) % ring.count])
            let reach = min(corner, here.distance(to: before) / 2, here.distance(to: after) / 2)
            let start = here + (before - here) / here.distance(to: before) * reach
            let end = here + (after - here) / here.distance(to: after) * reach
            return (0 ... 5).map { step in
                let part = Double(step) / 5
                return start.mixed(with: here, by: part).mixed(with: here.mixed(with: end, by: part), by: part)
            }
        }
    }

    /// A line as a shape with this much on either side, and round ends.
    static func band(_ route: [Spot], _ half: Double) -> [Spot] {
        func way(_ index: Int) -> Spot {
            let way = route[min(index + 1, route.count - 1)] - route[max(index - 1, 0)]
            return way / max(way.length, 1e-9)
        }
        func side(_ sign: Double) -> [Spot] { route.indices.map { route[$0] + Spot(way($0).y, -way($0).x) * half * sign } }
        func cap(_ index: Int, _ sign: Double) -> [Spot] {
            (1 ..< 8).map { route[index] + Spot(way(index).y, -way(index).x).turned(by: Double($0) / 8 * .pi) * half * sign }
        }
        guard route.count > 1 else { return round(route.first?.x ?? 0, route.first?.y ?? 0, half) }
        return side(1) + cap(route.count - 1, 1) + side(-1).reversed() + cap(0, -1)
    }

    /// One outline around shapes that lie on each other.
    static func union(_ shapes: [[Spot]]) -> [Spot] {
        guard let first = shapes.first else { return [] }
        let path = shapes.dropFirst().reduce(ring(first)) { $0.union(ring($1)) }
        return pieces(of: path).max { $0.count < $1.count } ?? first
    }

    /// The shape of a rubber band around some spots, by Andrew's rule.
    static func hull(_ spots: [Spot]) -> [Spot] {
        let sorted = spots.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        func half(_ spots: [Spot]) -> [Spot] {
            spots.reduce(into: [Spot]()) { half, spot in
                while half.count > 1, isRightTurn(half[half.count - 2], half[half.count - 1], spot) { half.removeLast() }
                half.append(spot)
            }.dropLast()
        }
        return half(sorted) + half(sorted.reversed())
    }

    private static func isRightTurn(_ a: Spot, _ b: Spot, _ c: Spot) -> Bool { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) <= 0 }

    static func turned(_ spots: [Spot], _ degrees: Double, around center: Pair) -> [Spot] {
        let middle = Spot(center.0, center.1)
        return spots.map { middle + ($0 - middle).turned(by: degrees * .pi / 180) }
    }

    /// Mirrored at the upright line through x.
    static func mirrored(_ spots: [Spot], at x: Double) -> [Spot] { spots.map { Spot(2 * x - $0.x, $0.y) } }

    static func moved(_ spots: [Spot], _ x: Double, _ y: Double, scale: Double = 1) -> [Spot] { spots.map { $0 * scale + Spot(x, y) } }

    static func ring(_ spots: [Spot]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: spots.map { CGPoint(x: $0.x, y: $0.y) })
        path.closeSubpath()
        return path
    }

    private static func pieces(of path: CGPath) -> [[Spot]] {
        var pieces: [[Spot]] = []
        path.flattened(threshold: 0.1).applyWithBlock { element in
            let point = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: pieces.append([Spot(point[0].x, point[0].y)])
            case .addLineToPoint where !pieces.isEmpty: pieces[pieces.count - 1].append(Spot(point[0].x, point[0].y))
            default: break
            }
        }
        return pieces.map { piece in piece.count > 1 && piece[0].distance(to: piece[piece.count - 1]) < 0.01 ? Array(piece.dropLast()) : piece }
    }
}
