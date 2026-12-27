import CoreGraphics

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
    }

    /// How far apart the points are that are kept. The waves of the hand are ten times as long.
    private static let spacing: CGFloat = 14
    /// Shorter than this, a line has no direction any more and is a dot.
    private static let shortest: CGFloat = 0.75

    private let points: [Point]

    /// An arrow or an edge, thinner where it starts. `length` is how long it is when it is made.
    init(arrow length: CGFloat, weight: CGFloat, seed: String) {
        let length = max(length, Self.spacing)
        points = Self.points(length: length, pen: InkPen(weight: weight, wobble: 0.4, entry: 0.8), seed: inkSeed(seed))
            .map { Point(along: $0.along / length, sway: $0.sway, half: $0.half) }
    }

    /// A long line of the grid. The hand sets the pen down anew every now and then, at another place for every line.
    init(line length: CGFloat, weight: CGFloat, wobble: CGFloat = 1.1, seed: String) {
        let (length, mixed) = (max(length, Self.spacing), inkSeed(seed))
        let pen = InkPen(weight: weight, wobble: wobble)
        let first = -Self.reach * CGFloat(mixed % 89) / 89
        let count = Int(((length - first) / Self.reach).rounded(.up))
        points = (0 ..< count).flatMap { index -> [Point] in
            let start = first + Self.reach * CGFloat(index)
            let part = Self.points(length: Self.reach, pen: pen, seed: mixed &+ UInt64(index) &* 7_919)
            return part.dropLast().map { Point(along: ($0.along + start) / length, sway: $0.sway, half: $0.half) }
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

    /// Adds its outline between two places, cut at the edge of `frame`.
    func add(to path: CGMutablePath, from start: CGPoint, to end: CGPoint, within frame: CGRect) {
        let (gap, length) = (end - start, start.distance(to: end))
        guard length > Self.shortest else { return addDot(to: path, at: start, within: frame) }
        guard let part = Self.part(from: start, to: end, within: frame) else { return }
        let side = CGPoint(x: gap.y / length, y: -gap.x / length)
        let inner = points.filter { part.lowerBound < $0.along && $0.along < part.upperBound }
        let spine = [point(at: part.lowerBound)] + inner + [point(at: part.upperBound)]
        let left = spine.map { start + gap * $0.along + side * ($0.sway + $0.half) }
        let right = spine.reversed().map { start + gap * $0.along + side * ($0.sway - $0.half) }
        path.addLines(between: left + right)
        path.closeSubpath()
    }

    private func addDot(to path: CGMutablePath, at place: CGPoint, within frame: CGRect) {
        guard frame.contains(place), let half = points.first?.half else { return }
        path.addEllipse(in: CGRect(center: place, size: CGSize(width: half * 2, height: half * 2)))
    }

    /// Between the two points around it.
    private func point(at along: CGFloat) -> Point {
        let next = points.firstIndex { $0.along >= along } ?? points.count - 1
        let (a, b) = (points[max(next - 1, 0)], points[next])
        let part = b.along > a.along ? max(0, min(1, (along - a.along) / (b.along - a.along))) : 0
        return Point(along: along, sway: a.sway + (b.sway - a.sway) * part, half: a.half + (b.half - a.half) * part)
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
