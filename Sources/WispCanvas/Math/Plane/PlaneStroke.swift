import CoreGraphics
import Foundation

/// A stroke that the pen made once and that then only moves.
///
/// Every line of a plane is straight at every moment, because a linear map takes lines to lines. So a stroke only has to know
/// how far the hand strayed from the line and how thick it was, and each frame lays that between two new ends. It keeps its
/// weight and its small waves however far it is stretched, and never shimmers.
struct PlaneStroke {
    private struct Point {
        /// From 0 at the start to 1 at the end.
        let along: CGFloat
        /// To the left of the line, in points on the paper.
        let sway: CGFloat
        let half: CGFloat
        /// How long the waves are here, next to the ones of the hand.
        var stretch: CGFloat = 1
    }

    /// How far apart the points are that are kept. The waves of the hand are ten times as long.
    private static let spacing: CGFloat = 14
    /// Shorter than this, a line has no direction any more and is a dot.
    private static let shortest: CGFloat = 0.75
    /// Waves that get shorter than this part of what the hand draws get flatter as well, or a line that shrinks would shiver.
    private static let calm: CGFloat = 0.6

    private let points: [Point]
    /// How long it is as the hand drew it, in points.
    private let drawn: CGFloat

    /// An arrow or an edge, thinner where it starts. `length` is how long it is when it is made.
    init(arrow length: CGFloat, weight: CGFloat, seed: String) {
        let length = max(length, Self.spacing)
        drawn = length
        points = Self.points(length: length, pen: InkPen(weight: weight, wobble: 0.4, entry: 0.8), seed: inkSeed(seed))
            .map { Point(along: $0.along / length, sway: $0.sway, half: $0.half) }
    }

    /// A long line of the grid. The hand sets the pen down anew every now and then, at another place for every line.
    ///
    /// Only the `sight` points in its middle can be seen at the start. Further out the waves get longer with the distance, since a
    /// map that brings those parts into view shrinks them as much. So a line of any length takes few points.
    init(line length: CGFloat, sight: CGFloat = .infinity, weight: CGFloat, wobble: CGFloat = 1.1, seed: String) {
        let (half, mixed) = (max(length, Self.spacing) / 2, inkSeed(seed))
        let near = min(half, max(sight, Self.spacing) / 2)
        let last = near * (1 + log(half / near))
        drawn = half * 2
        let pen = InkPen(weight: weight, wobble: wobble)
        let first = -Self.reach * CGFloat(mixed % 89) / 89
        let count = Int(((last * 2 - first) / Self.reach).rounded(.up))
        points = (0 ..< count).flatMap { index -> [Point] in
            let start = first + Self.reach * CGFloat(index) - last
            let part = Self.points(length: Self.reach, pen: pen, seed: mixed &+ UInt64(index) &* 7_919)
            return part.dropLast().map { point in
                let place = point.along + start
                let stretch = exp(max(abs(place) / near - 1, 0))
                let spread = stretch > 1 ? (place < 0 ? -near : near) * stretch : place
                return Point(along: (spread / half + 1) / 2, sway: point.sway, half: point.half, stretch: stretch)
            }
        }
    }

    /// How far a hand draws without lifting the pen.
    private static let reach: CGFloat = 260

    /// One stroke of the engine's pen, with `along` still in points.
    private static func points(length: CGFloat, pen: InkPen, seed: UInt64) -> [Point] {
        let stroke = InkStroke.line([.zero, CGPoint(x: length, y: 0)], pen: pen, seed: seed)
        let last = stroke.points.count - 1
        let stride = max(1, Int((spacing * CGFloat(last) / length).rounded()))
        return stroke.points.indices.filter { $0.isMultiple(of: stride) || $0 == last }.map { index in
            Point(along: stroke.points[index].x, sway: -stroke.points[index].y, half: stroke.halfWidths[index])
        }
    }

    /// Adds its outline between two places, cut at the edge of `frame`. `thickness` is next to the weight it was made with.
    func add(to path: CGMutablePath, from start: CGPoint, to end: CGPoint, within frame: CGRect, thickness: CGFloat = 1) {
        let (gap, length) = (end - start, start.distance(to: end))
        guard length > Self.shortest else { return addDot(to: path, at: start, within: frame, thickness: thickness) }
        guard let part = Self.part(from: start, to: end, within: frame) else { return }
        let side = CGPoint(x: gap.y / length, y: -gap.x / length)
        let inner = points.filter { part.lowerBound < $0.along && $0.along < part.upperBound }
        let spine = [point(at: part.lowerBound)] + inner + [point(at: part.upperBound)]
        let sways = spine.map { $0.sway * min(1, length / drawn * $0.stretch / Self.calm) }
        let left = zip(spine, sways).map { start + gap * $0.along + side * ($1 + $0.half * thickness) }
        let right = zip(spine, sways).reversed().map { start + gap * $0.along + side * ($1 - $0.half * thickness) }
        path.addLines(between: left + right)
        path.closeSubpath()
    }

    private func addDot(to path: CGMutablePath, at place: CGPoint, within frame: CGRect, thickness: CGFloat) {
        guard frame.contains(place), let width = points.first.map({ $0.half * 2 * thickness }) else { return }
        path.addEllipse(in: CGRect(center: place, size: CGSize(width: width, height: width)))
    }

    /// Between the two points around it.
    private func point(at along: CGFloat) -> Point {
        let next = points.firstIndex { $0.along >= along } ?? points.count - 1
        let (a, b) = (points[max(next - 1, 0)], points[next])
        let part = b.along > a.along ? max(0, min(1, (along - a.along) / (b.along - a.along))) : 0
        func between(_ value: KeyPath<Point, CGFloat>) -> CGFloat { a[keyPath: value] + (b[keyPath: value] - a[keyPath: value]) * part }
        return Point(along: along, sway: between(\.sway), half: between(\.half), stretch: between(\.stretch))
    }

    /// Which part of a line is inside of a frame, or nil when none is.
    static func part(from start: CGPoint, to end: CGPoint, within frame: CGRect) -> ClosedRange<CGFloat>? {
        let sides = [
            (start.x - end.x, start.x - frame.minX), (end.x - start.x, frame.maxX - start.x), (start.y - end.y, start.y - frame.minY),
            (end.y - start.y, frame.maxY - start.y),
        ]
        var (low, high) = (CGFloat(0), CGFloat(1))
        for (rate, room) in sides {
            // A line along this side is in or out as a whole.
            if abs(rate) < 1e-9 {
                if room < 0 { return nil }
            } else if rate < 0 {
                low = max(low, room / rate)
            } else {
                high = min(high, room / rate)
            }
        }
        return low <= high ? low ... high : nil
    }
}
