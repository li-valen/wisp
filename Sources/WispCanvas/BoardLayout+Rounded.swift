import CoreGraphics

extension EdgeCurve {
    /// Straight stretches between points, with round corners.
    static func rounded(through points: [CGPoint], corner: CGFloat) -> EdgeCurve {
        let route = points.enumerated().filter { $0.offset == 0 || $0.element.distance(to: points[$0.offset - 1]) > 0.5 }.map(\.element)
        guard let first = route.first, let last = route.last, route.count > 1 else {
            return EdgeCurve(start: points.first ?? .zero, segments: [])
        }
        var (segments, place) = ([Segment](), first)
        for index in route.indices.dropFirst().dropLast() {
            let (previous, turn, next) = (route[index - 1], route[index], route[index + 1])
            let (before, after) = (previous.distance(to: turn), turn.distance(to: next))
            let radius = min(corner, before / 2, after / 2)
            let (start, end) = (turn.moved(toward: previous, by: radius / before), turn.moved(toward: next, by: radius / after))
            if place.distance(to: start) > 0.01 { segments.append(.line(from: place, to: start)) }
            segments.append(Segment(
                control1: start.moved(toward: turn, by: 0.552), control2: end.moved(toward: turn, by: 0.552), end: end
            ))
            place = end
        }
        return EdgeCurve(start: first, segments: segments + [.line(from: place, to: last)])
    }
}
