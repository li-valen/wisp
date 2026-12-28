import CoreGraphics
import WispVisuals

/// Finds where a formula in x and y is zero: first the squares of a fine net in which it changes its sign, then the exact places on their sides, and
/// from side to side the curve itself.
struct ContourTracer {
    private enum Fine {
        /// The side of a square, in points.
        static let cell: CGFloat = 10
        /// The net lies a little askew to round numbers, or a straight line could run right through its knots.
        static let askew: CGFloat = 0.381
        static let halvings = 24
        /// A value this much smaller than those around it is zero.
        static let nothing = 0.004
        static let error: CGFloat = 0.12
        static let depth = 5
        /// How far a curve may stick out between two of its places, next to the way between them. Corners do, through the side of a square.
        static let tip: CGFloat = 1.3
        static let longestEnd: CGFloat = 160
    }

    /// The way of the curve through one square, from one of its sides to another.
    private struct Way {
        let from: Int, to: Int
        let route: [CGPoint]
    }

    let box: CGRect
    /// The formula at a place on the paper.
    let value: (CGPoint) -> Double

    init(_ formula: SpotFormula, in room: StageRoom) {
        box = room.reach
        value = { formula.value(at: room.spot($0)) }
    }

    func trace() -> TracedCurve {
        TracedCurve(pieces: chains(of: ways()).map(settled))
    }

    // MARK: - The net

    private func ways() -> [Way] {
        let (columns, rows) = (Int(box.width / Fine.cell) + 2, Int(box.height / Fine.cell) + 2)
        func knot(_ column: Int, _ row: Int) -> CGPoint {
            CGPoint(x: box.minX + (CGFloat(column) - Fine.askew) * Fine.cell, y: box.minY + (CGFloat(row) - Fine.askew) * Fine.cell)
        }
        let width = columns + 1
        let values = (0 ... rows).flatMap { row in (0 ... columns).map { value(knot($0, row)) } }
        var crossings: [Int: CGPoint?] = [:]
        /// Each side of a square has a number, and its neighbour knows it by the same one.
        func crossing(_ side: Int, _ from: (Int, Int), _ to: (Int, Int)) -> CGPoint? {
            if let known = crossings[side] { return known }
            let found = zero(knot(from.0, from.1), knot(to.0, to.1), values[from.1 * width + from.0], values[to.1 * width + to.0])
            crossings[side] = .some(found)
            return found
        }
        var ways: [Way] = []
        for row in 0 ..< rows {
            for column in 0 ..< columns {
                let first = row * width + column
                let corners = [values[first], values[first + 1], values[first + width + 1], values[first + width]]
                let signs = corners.map { $0 >= 0 }
                guard signs.contains(true), signs.contains(false), corners.allSatisfy(\.isFinite) else { continue }
                // Around the square: above, right, below, left.
                let sides: [(Int, (Int, Int), (Int, Int))] = [
                    (first * 2, (column, row), (column + 1, row)), ((first + 1) * 2 + 1, (column + 1, row), (column + 1, row + 1)),
                    ((first + width) * 2, (column, row + 1), (column + 1, row + 1)), (first * 2 + 1, (column, row), (column, row + 1)),
                ]
                for (from, to) in pairs(signs, middle: knot(column, row).moved(toward: knot(column + 1, row + 1), by: 0.5)) {
                    guard let start = crossing(sides[from].0, sides[from].1, sides[from].2),
                          let end = crossing(sides[to].0, sides[to].1, sides[to].2) else { continue }
                    ways.append(Way(from: sides[from].0, to: sides[to].0, route: [start] + bend(start, end, Fine.depth) + [end]))
                }
            }
        }
        return ways
    }

    /// Which sides the curve joins. With four of them, the value in the middle tells which ones belong together.
    private func pairs(_ signs: [Bool], middle: CGPoint) -> [(Int, Int)] {
        let crossed = (0 ..< 4).filter { signs[$0] != signs[($0 + 1) % 4] }
        guard crossed.count == 4 else { return crossed.count == 2 ? [(crossed[0], crossed[1])] : [] }
        return (value(middle) >= 0) == signs[0] ? [(0, 1), (2, 3)] : [(3, 0), (1, 2)]
    }

    // MARK: - Exact places

    /// The place between two others where the value is zero. Nil where it only jumps over zero, as at a pole.
    private func zero(_ from: CGPoint, _ to: CGPoint, _ first: Double, _ last: Double) -> CGPoint? {
        guard (first >= 0) != (last >= 0) else { return nil }
        var (low, high, below, above) = (CGFloat(0), CGFloat(1), first, last)
        let goal = min(abs(first), abs(last)) * Fine.nothing
        for round in 0 ..< Fine.halvings {
            // Straight between the two values, and now and then the middle, in case that is slow.
            let part = round % 3 == 2 ? (low + high) / 2 : low + (high - low) * below / (below - above)
            let place = from.moved(toward: to, by: part), now = value(place)
            guard now.isFinite else { return nil }
            if abs(now) <= goal || high - low < 1e-6 { return abs(now) <= max(abs(first), abs(last)) ? place : nil }
            if (now >= 0) == (first >= 0) { (low, below) = (part, now) } else { (high, above) = (part, now) }
        }
        return min(abs(below), abs(above)) <= max(abs(first), abs(last)) * 0.1 ? from.moved(toward: to, by: (low + high) / 2) : nil
    }

    /// The curve between two of its places that are close to each other.
    private func bend(_ from: CGPoint, _ to: CGPoint, _ depth: Int) -> [CGPoint] {
        let length = from.distance(to: to)
        guard depth > 0, length > 0.5, let middle = pulled(from.moved(toward: to, by: 0.5), along: from, to, by: length * Fine.tip) else { return [] }
        guard middle.distance(fromLine: from, to) > Fine.error else { return [middle] }
        return bend(from, middle, depth - 1) + [middle] + bend(middle, to, depth - 1)
    }

    /// Moves a place onto the curve, straight across the way from one place to another. Nil when the curve is not that near.
    private func pulled(_ place: CGPoint, along from: CGPoint, _ to: CGPoint, by most: CGFloat) -> CGPoint? {
        let length = max(from.distance(to: to), 1e-9)
        let across = CGVector(dx: (from.y - to.y) / length, dy: (to.x - from.x) / length)
        func moved(_ way: CGFloat) -> CGPoint { CGPoint(x: place.x + across.dx * way, y: place.y + across.dy * way) }
        var (last, lastValue) = (CGFloat(0), value(place))
        guard lastValue.isFinite else { return nil }
        if lastValue == 0 { return place }
        var way = min(0.5, most / 2)
        // Where there is no value on this side, there may be on the other.
        if !value(moved(way)).isFinite { way = -way }
        for _ in 0 ..< 5 {
            let now = value(moved(way))
            guard now.isFinite else { return nil }
            if now == lastValue { return abs(way - last) < 0.01 ? moved(way) : nil }
            let next = way - (way - last) * now / (now - lastValue)
            guard abs(next) <= most else { return nil }
            (last, lastValue, way) = (way, now, next)
            if abs(way - last) < 0.02 { break }
        }
        return moved(way)
    }

    // MARK: - One line after the other

    private func chains(of ways: [Way]) -> [[CGPoint]] {
        var ends: [Int: [Int]] = [:]
        for (index, way) in ways.enumerated() {
            ends[way.from, default: []].append(index)
            ends[way.to, default: []].append(index)
        }
        var isUsed = Array(repeating: false, count: ways.count)
        func follow(_ start: Int, from side: Int) -> [CGPoint] {
            var (route, side, next) = ([CGPoint](), side, Optional(start))
            while let index = next {
                isUsed[index] = true
                let way = ways[index], isForward = way.from == side
                route += (isForward ? way.route : way.route.reversed()).dropFirst(route.isEmpty ? 0 : 1)
                side = isForward ? way.to : way.from
                next = ends[side]?.first { !isUsed[$0] }
            }
            return route
        }
        // Open lines first, from their ends. What is left then are rings.
        let open = ways.indices.flatMap { index in [ways[index].from, ways[index].to].filter { ends[$0]?.count == 1 }.map { (index, $0) } }
        let lines = open.compactMap { index, side in isUsed[index] ? nil : follow(index, from: side) }
        return lines + ways.indices.compactMap { index in isUsed[index] ? nil : follow(index, from: ways[index].from) }
    }

    /// The same line with a start that does not depend on the net, or the pen would jump about while the curve moves.
    private func settled(_ route: [CGPoint]) -> [CGPoint] {
        guard let first = route.first, let last = route.last else { return route }
        guard first.distance(to: last) < 1e-6, route.count > 3 else {
            let route = first.x + first.y * 0.01 <= last.x + last.y * 0.01 ? route : route.reversed()
            return extended(extended(route).reversed()).reversed()
        }
        let ring = Array(route.dropLast())
        let turn = zip(ring, ring.dropFirst() + ring.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }
        let even = turn < 0 ? ring : ring.reversed()
        let start = even.indices.max { even[$0].x - even[$0].y * 0.01 < even[$1].x - even[$1].y * 0.01 } ?? 0
        return Array(even[start...] + even[..<start] + even[start ... start])
    }

    /// A line that ends in the middle of the paper goes on to the very end, where the formula stops having values.
    private func extended(_ route: [CGPoint]) -> [CGPoint] {
        guard route.count > 1, let end = route.last, box.insetBy(dx: 1, dy: 1).contains(end) else { return route }
        var (route, step, passed) = (route, CGFloat(2), CGFloat(0))
        while step > 0.05, passed < Fine.longestEnd {
            let (before, last) = (route[route.count - 2], route[route.count - 1])
            let length = max(before.distance(to: last), 1e-9)
            let goal = CGPoint(x: last.x + (last.x - before.x) / length * step, y: last.y + (last.y - before.y) / length * step)
            if let place = pulled(goal, along: last, goal, by: step), box.contains(place) {
                route.append(place)
                passed += step
            } else {
                step /= 2
            }
        }
        return route
    }
}

private extension CGPoint {
    func moved(toward other: CGPoint, by part: CGFloat) -> CGPoint { CGPoint(x: x + (other.x - x) * part, y: y + (other.y - y) * part) }
}
