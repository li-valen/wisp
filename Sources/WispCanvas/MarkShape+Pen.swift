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
            away: CGVector(dx: (end.x - before.x) / length, dy: (end.y - before.y) / length), isFine: true
        )
    }

    /// One stroke for each line of text, which is as high as its zone.
    static func marker(_ bands: [CGRect], _ index: Int, _ label: String) -> MarkShape {
        let bands = bands.map { $0.insetBy(dx: -markerAir, dy: 0) }
        let routes = bands.map { [CGPoint(x: $0.minX, y: $0.midY), CGPoint(x: $0.maxX, y: $0.midY)] }
        return MarkShape(.marker, index, label, routes: routes, anchor: bands.reduce(.null) { $0.union($1) }, zones: bands)
    }

    /// Two places give a straight line, and more a smooth one that never loops between them (a centripetal Catmull-Rom spline).
    private static func curve(through places: [CGPoint]) -> [CGPoint] {
        let places = places.reduce(into: [CGPoint]()) { kept, place in
            if kept.last.map({ $0.distance(to: place) > 0.5 }) ?? true { kept.append(place) }
        }
        guard places.count > 1 else { return places + places }
        let first = CGPoint(x: 2 * places[0].x - places[1].x, y: 2 * places[0].y - places[1].y)
        let (end, beforeEnd) = (places[places.count - 1], places[places.count - 2])
        let all = [first] + places + [CGPoint(x: 2 * end.x - beforeEnd.x, y: 2 * end.y - beforeEnd.y)]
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
