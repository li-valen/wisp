import CoreGraphics

/// One stroke of the engine's pen for a drawing that can move.
///
/// The hand strays by the part of the stroke that is done, not by the points passed. So a stroke that is drawn again a
/// frame later, a little longer or turned, keeps every swell where it was and never shimmers. The same seed always gives the same
/// hand.
public struct StageStroke: Sendable {
    /// How the pen is held. Lengths are in points.
    public struct Grip: Equatable, Sendable {
        public var weight: CGFloat
        public var wobble: CGFloat
        /// Thickness at the two ends, as a part of the weight.
        public var entry: CGFloat
        public var exit: CGFloat
        /// How long the stroke takes to reach its full weight.
        public var taper: CGFloat

        public init(weight: CGFloat = 2, wobble: CGFloat = 0.8, entry: CGFloat = 0.85, exit: CGFloat = 0.8, taper: CGFloat = 10) {
            (self.weight, self.wobble, self.entry, self.exit, self.taper) = (weight, wobble, entry, exit, taper)
        }

        public static let line = Grip()
        public static let bold = Grip(weight: 2.6, wobble: 0.8, entry: 0.9, exit: 0.85)
        public static let thin = Grip(weight: 1.2, wobble: 0.6, entry: 0.7, exit: 0.6)
    }

    private enum Hand {
        static let nibAngle: CGFloat = -0.7
        static let nibContrast: CGFloat = 0.24
        static let spacing: CGFloat = 5
        static let mostPoints = 700
        /// A stroke at least this long strays by the whole wobble. A short one stays calm.
        static let fullLength: CGFloat = 240
        static let headAngle: CGFloat = 0.47
    }

    let stroke: InkStroke

    /// The center line, for whoever has to stay clear of it.
    public var course: [CGPoint] { stroke.points }

    /// The filled outline, up to a part of its length.
    public func path(upTo part: CGFloat = 1) -> CGPath { stroke.path(upTo: part) }

    /// An open stroke through these points, exactly from the first to the last. Corners stay where they are.
    public static func line(_ route: [CGPoint], _ grip: Grip = .line, seed: String) -> StageStroke {
        StageStroke(stroke: inked(filled(route), grip, seed: inkSeed(seed), lap: nil))
    }

    /// A closed shape. It starts a little way along its first side and runs a touch past its start, as a hand does.
    public static func loop(_ outline: [CGPoint], _ grip: Grip = Grip(entry: 0.55, exit: 0.4), seed: String) -> StageStroke {
        let number = inkSeed(seed)
        guard outline.count > 2, let first = outline.first else { return line(outline, grip, seed: seed) }
        let lap = length(outline + [first])
        guard lap > 1 else { return line(outline, grip, seed: seed) }
        let start = outline[0].distance(to: outline[1]) * (0.14 + 0.16 * CGFloat(number % 97) / 97)
        let route = section(of: outline + outline + [first], from: start, to: start + lap + min(9, lap * 0.06))
        return StageStroke(stroke: inked(filled(route), grip, seed: number, lap: lap))
    }

    /// The two strokes of an arrowhead. `back` is a point on the line that the head sits on.
    public static func head(at tip: CGPoint, from back: CGPoint, length: CGFloat = 12, _ grip: Grip = Grip(weight: 2.2, wobble: 0, exit: 0.6, taper: 6)) -> [StageStroke] {
        let angle = atan2(back.y - tip.y, back.x - tip.x)
        return [-1, 1].map { side in
            let turned = angle + side * Hand.headAngle
            return line([tip, CGPoint(x: tip.x + cos(turned) * length, y: tip.y + sin(turned) * length)], grip, seed: "head")
        }
    }

    /// The same line cut into dashes, drawn with one hand.
    public static func dashes(_ route: [CGPoint], _ grip: Grip = .line, on: CGFloat = 7, off: CGFloat = 6, seed: String) -> [StageStroke] {
        let total = length(route)
        guard total > on else { return [line(route, grip, seed: seed)] }
        // A whole number of dashes, so that the line ends on one.
        let count = max(1, ((total - on) / (on + off)).rounded())
        let step = (total - on) / count
        return (0 ... Int(count)).map { index in
            let start = CGFloat(index) * step
            return line(section(of: route, from: start, to: start + on), grip, seed: seed)
        }
    }
}

// MARK: - The hand

private extension StageStroke {
    static func length(_ route: [CGPoint]) -> CGFloat { zip(route, route.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) } }

    /// The points as they are, with more between those that are far apart. So a corner never moves along a side.
    static func filled(_ route: [CGPoint]) -> [CGPoint] {
        let route = route.filter { $0.x.isFinite && $0.y.isFinite }
        guard let first = route.first, length(route).isFinite else { return [] }
        let spacing = max(Hand.spacing, length(route) / CGFloat(Hand.mostPoints))
        return zip(route, route.dropFirst()).reduce(into: [first]) { points, ends in
            let pieces = max(1, Int((ends.0.distance(to: ends.1) / spacing).rounded(.up)))
            points += (1 ... pieces).map { ends.0.moved(toward: ends.1, by: CGFloat($0) / CGFloat(pieces)) }
        }
    }

    /// The part of a route between two distances from its start.
    static func section(of route: [CGPoint], from start: CGFloat, to end: CGFloat) -> [CGPoint] {
        var (points, passed): ([CGPoint], CGFloat) = ([], 0)
        for (from, to) in zip(route, route.dropFirst()) {
            let side = from.distance(to: to)
            guard side > 0 else { continue }
            if passed + side > start, points.isEmpty { points.append(from.moved(toward: to, by: max(0, (start - passed) / side))) }
            if !points.isEmpty {
                if passed + side >= end { return points + [from.moved(toward: to, by: (end - passed) / side)] }
                points.append(to)
            }
            passed += side
        }
        return points
    }

    /// `lap` is the length once around a closed shape. The hand then strays the same way on every lap.
    static func inked(_ route: [CGPoint], _ grip: Grip, seed: UInt64, lap: CGFloat?) -> InkStroke {
        guard route.count > 1 else { return InkStroke(points: route, halfWidths: route.map { _ in grip.weight / 2 }) }
        let steps = zip(route, route.dropFirst()).reduce(into: [CGFloat(0)]) { $0.append($0[$0.count - 1] + $1.0.distance(to: $1.1)) }
        let total = max(steps[steps.count - 1], 0.001)
        let (sway, swell) = (Sway(seed: seed, isClosed: lap != nil), Sway(seed: seed &* 31 &+ 7, isClosed: lap != nil))
        let reach = grip.wobble * min(1, total / Hand.fullLength)
        let swing = min(0.12, 0.7 / max(grip.weight, 0.1)) * min(1, total / Hand.fullLength)
        var (points, widths): ([CGPoint], [CGFloat]) = ([], [])
        points.reserveCapacity(route.count)
        widths.reserveCapacity(route.count)
        for index in route.indices {
            let (step, part) = (steps[index], steps[index] / (lap ?? total))
            let normal = normal(of: route, at: index)
            let hold = lap == nil ? smooth(min(step, total - step) / 16) : 1
            let past = lap.map { max(0, step - $0) } ?? 0
            let away = sway.value(at: part) * reach * hold + min(0.7, past * 0.08)
            points.append(CGPoint(x: route[index].x + normal.dx * away, y: route[index].y + normal.dy * away))
            let nib = 1 - Hand.nibContrast / 2 + Hand.nibContrast * abs(normal.dx * cos(Hand.nibAngle) + normal.dy * sin(Hand.nibAngle))
            let entry = grip.entry + (1 - grip.entry) * smooth(step / grip.taper)
            let exit = grip.exit + (1 - grip.exit) * smooth((total - step) / grip.taper)
            widths.append(grip.weight / 2 * nib * (1 + swing * swell.value(at: part)) * entry * exit)
        }
        return InkStroke(points: points, halfWidths: widths)
    }

    static func normal(of line: [CGPoint], at index: Int) -> CGVector {
        let (before, after) = (line[max(index - 1, 0)], line[min(index + 1, line.count - 1)])
        let length = max(before.distance(to: after), 0.0001)
        return CGVector(dx: (after.y - before.y) / length, dy: (before.x - after.x) / length)
    }

    static func smooth(_ value: CGFloat) -> CGFloat {
        let part = max(0, min(1, value))
        return part * part * (3 - 2 * part)
    }
}

/// Two slow waves on top of each other, from -1 to 1, over the length of one stroke.
private struct Sway {
    let (first, second, waves, overtone): (CGFloat, CGFloat, CGFloat, CGFloat)

    init(seed: UInt64, isClosed: Bool) {
        let mixed = (seed ^ (seed >> 29)) &* 0x9E37_79B9_7F4A_7C15
        first = CGFloat(mixed % 6283) / 1000
        second = CGFloat((mixed >> 20) % 6283) / 1000
        waves = isClosed ? 2 : 1.5 + CGFloat((mixed >> 40) % 100) / 100
        overtone = isClosed ? 2 : 2.1
    }

    func value(at part: CGFloat) -> CGFloat {
        let turn = part * waves * 2 * .pi
        return 0.84 * sin(turn + first) + 0.16 * sin(turn * overtone + second)
    }
}
