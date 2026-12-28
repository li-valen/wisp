import CoreGraphics

// Wisp's own: the free pen and the highlighter.

extension MarkShape {
    /// How far the highlighter runs past its words on the left and right, as a hand does.
    static let markerAir: CGFloat = 3
    private static let endSize = CGSize(width: 10, height: 10)
    private static let zoneSize = CGSize(width: 18, height: 18)
    /// Zones this far apart leave no gap.
    private static let zoneStep: CGFloat = 14
    private static let sampleStep: CGFloat = 8
    /// How far a corner turns at least, in radians, and how much of that the places beside it may turn the same way.
    private static let leastCorner: CGFloat = 1.1, cornerNeighbor: CGFloat = 0.25
    /// Beside another one or in a closed shape, a turn like this is always a corner: about 75 degrees.
    private static let sharpCorner: CGFloat = 1.3
    /// A line that ends this near to its start is closed.
    private static let closedReach: CGFloat = 6
    private static let cornerRadius: CGFloat = 8

    /// A line drawn by hand through some places. Its label stands at its end, where a hand would write it.
    static func pen(_ places: [CGPoint], _ index: Int, _ label: String) -> MarkShape {
        let route = curve(through: places)
        let (before, end) = (route[max(route.count - 4, 0)], route[route.count - 1])
        let length = max(before.distance(to: end), 0.001)
        let zones = route.reduce(into: [CGPoint]()) { spots, point in
            if spots.last.map({ $0.distance(to: point) >= zoneStep }) ?? true { spots.append(point) }
        }
        return MarkShape(
            .pen, index, label, routes: [route], anchor: CGRect(center: end, size: endSize), zones: zones.map { CGRect(center: $0, size: zoneSize) },
            away: CGVector(dx: (end.x - before.x) / length, dy: (end.y - before.y) / length)
        )
    }

    /// One stroke for each line of text, which is as high as its zone.
    static func marker(_ bands: [CGRect], _ index: Int, _ label: String) -> MarkShape {
        let bands = bands.map { $0.insetBy(dx: -markerAir, dy: 0) }
        let routes = bands.map { band -> [CGPoint] in
            // Its round ends reach past the line.
            let end = min(band.height * 0.4, band.width / 4)
            return [CGPoint(x: band.minX + end, y: band.midY + 0.6), CGPoint(x: band.maxX - end, y: band.midY - 0.6)]
        }
        return MarkShape(.marker, index, label, routes: routes, anchor: bands.reduce(.null) { $0.union($1) }, zones: bands)
    }

    /// Two places give a straight line, and more a smooth one that never loops between them (a centripetal Catmull-Rom spline). Where a way
    /// turns a corner, as from one street into another, it follows the corner.
    private static func curve(through places: [CGPoint]) -> [CGPoint] {
        let places = places.reduce(into: [CGPoint]()) { kept, place in
            if kept.last.map({ $0.distance(to: place) > 0.5 }) ?? true { kept.append(place) }
        }
        guard places.count > 1 else { return places + places }
        let corners = corners(of: places), ends = [0] + corners + [places.count - 1]
        // A closed line without a corner goes on where it began.
        if corners.isEmpty, isClosed(places) { return spline(through: places, before: places[places.count - 2], after: places[1]) }
        return zip(ends, ends.dropFirst()).reduce(into: [CGPoint]()) { route, part in
            let run = Array(places[part.0 ... part.1])
            let start = part.0 == 0 ? run[0] : run[0].moved(toward: run[1], by: bend(from: run[0], to: run[1]))
            let last = run.count - 1, stop = part.1 == places.count - 1 ? run[last] : run[last].moved(toward: run[last - 1], by: bend(from: run[last], to: run[last - 1]))
            if let before = route.last { route += [0.25, 0.5, 0.75].map { before.moved(toward: run[0], by: $0).moved(toward: run[0].moved(toward: start, by: $0), by: $0) } }
            route += spline(through: [start] + run.dropFirst().dropLast() + [stop])
        }
    }

    /// Where a corner starts to be round, as a part of the way to the next place.
    private static func bend(from corner: CGPoint, to next: CGPoint) -> CGFloat { min(cornerRadius / corner.distance(to: next), 0.3) }

    /// Sharp turns. In a curve that is sent as a few places, the ones beside it turn the same way, but not as much. Squares and triangles have
    /// several in a row, and so does whatever ends where it began.
    private static func corners(of places: [CGPoint]) -> [Int] {
        guard places.count > 3 else { return [] }
        let ways = zip(places, places.dropFirst()).map { atan2($1.y - $0.y, $1.x - $0.x) }
        func turn(_ from: CGFloat, _ to: CGFloat) -> CGFloat { remainder(to - from, 2 * .pi) }
        let isClosed = isClosed(places)
        let closing = isClosed ? turn(ways[ways.count - 1], ways[0]) : 0
        let turns = [closing] + zip(ways, ways.dropFirst()).map(turn) + [closing]
        return places.indices.dropFirst().dropLast().filter { index in
            guard abs(turns[index]) > leastCorner else { return false }
            let beside = [turns[index - 1], turns[index + 1]]
            return isClosed && abs(turns[index]) >= sharpCorner || beside.allSatisfy { $0 / turns[index] < cornerNeighbor || abs($0) >= sharpCorner }
        }
    }

    private static func isClosed(_ places: [CGPoint]) -> Bool { places.count > 3 && places[0].distance(to: places[places.count - 1]) < closedReach }

    private static func spline(through places: [CGPoint], before: CGPoint? = nil, after: CGPoint? = nil) -> [CGPoint] {
        func beyond(_ end: CGPoint, _ inner: CGPoint) -> CGPoint { CGPoint(x: 2 * end.x - inner.x, y: 2 * end.y - inner.y) }
        let last = places.count - 1
        let all = [before ?? beyond(places[0], places[1])] + places + [after ?? beyond(places[last], places[last - 1])]
        return [places[0]] + (1 ..< places.count).flatMap { piece(Array(all[($0 - 1) ... ($0 + 2)])) }
    }

    /// From the second of four places to the third, without the second.
    private static func piece(_ four: [CGPoint]) -> [CGPoint] {
        let knots = zip(four, four.dropFirst()).reduce(into: [CGFloat(0)]) { $0.append($0[$0.count - 1] + $1.0.distance(to: $1.1).squareRoot()) }
        func mixed(_ points: [CGPoint], _ span: Int, at time: CGFloat) -> [CGPoint] {
            points.indices.dropLast().map { index in
                let (from, to) = (knots[index], knots[index + span])
                return points[index].moved(toward: points[index + 1], by: (time - from) / (to - from))
            }
        }
        let count = max(4, Int(four[1].distance(to: four[2]) / sampleStep))
        return (1 ... count).map { step in
            guard step < count else { return four[2] }
            let time = knots[1] + (knots[2] - knots[1]) * CGFloat(step) / CGFloat(count)
            let bows = mixed(mixed(four, 1, at: time), 2, at: time)
            return bows[0].moved(toward: bows[1], by: (time - knots[1]) / (knots[2] - knots[1]))
        }
    }
}
