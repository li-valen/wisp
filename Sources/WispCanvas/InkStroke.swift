import CoreGraphics

/// How the pen is held for a stroke. Lengths are in points.
struct InkPen {
    let weight: CGFloat
    /// How far the hand strays from the true line, at most.
    let wobble: CGFloat
    /// Thickness at the two ends, as a part of the weight.
    let entry: CGFloat
    let exit: CGFloat
    /// How long a stroke takes to reach its full weight.
    let taper: CGFloat
    /// True for a line that must end exactly where it is told to.
    let isPinned: Bool

    init(weight: CGFloat, wobble: CGFloat, entry: CGFloat = 1, exit: CGFloat = 1, taper: CGFloat = 10, isPinned: Bool = true) {
        self.weight = weight
        self.wobble = wobble
        self.entry = entry
        self.exit = exit
        self.taper = taper
        self.isPinned = isPinned
    }
}

/// One pen stroke: a center line that strays a little and a width that swells and thins.
///
/// The same seed always gives the same stroke, so a drawing never shimmers when it is laid out again.
struct InkStroke: Sendable {
    let points: [CGPoint]
    let halfWidths: [CGFloat]
    var isFlat = false

    private static let nibAngle: CGFloat = -0.7
    private static let nibContrast: CGFloat = 0.24

    /// An open stroke along a line.
    static func line(_ route: [CGPoint], pen: InkPen, seed: UInt64) -> InkStroke {
        inked(resampled(route, spacing: 4), pen: pen, seed: seed)
    }

    /// A closed shape, drawn clockwise from the top left. The end runs a little past the start, as a hand does, and on the
    /// same line, so that the overlap never looks like a nick.
    static func loop(_ outline: [CGPoint], pen: InkPen, overshoot: CGFloat = 8, drift: CGFloat = 0.45, seed: UInt64) -> InkStroke {
        let ring = clockwise(resampled(outline + outline.prefix(1), spacing: 4).dropLast())
        guard ring.count > 3 else { return line(outline, pen: pen, seed: seed) }
        let box = ring.reduce(CGRect(origin: ring[0], size: .zero)) { $0.including($1) }
        let share = 0.14 + 0.16 * CGFloat(seed % 97) / 97
        let corner = CGPoint(x: box.minX + box.width * share, y: box.minY)
        let first = ring.indices.min { ring[$0].distance(to: corner) < ring[$1].distance(to: corner) } ?? 0
        let extra = max(2, Int(overshoot / 4))
        let route = (0 ... ring.count + extra).map { ring[(first + $0) % ring.count] }
        let stroke = inked(route, pen: pen, seed: seed, lap: ring.count)
        let from = CGFloat(route.count - extra * 2)
        let points = stroke.points.indices.map { index -> CGPoint in
            let past = max(0, CGFloat(index) - from) / CGFloat(extra * 2)
            guard past > 0 else { return stroke.points[index] }
            let normal = normal(of: route, at: index)
            return CGPoint(x: stroke.points[index].x + normal.dx * past * drift, y: stroke.points[index].y + normal.dy * past * drift)
        }
        return InkStroke(points: points, halfWidths: stroke.halfWidths)
    }

    /// The same stroke with straight ends, as a wide pen leaves them.
    var flat: InkStroke { InkStroke(points: points, halfWidths: halfWidths, isFlat: true) }

    /// The same center line drawn thicker, for the casing under it.
    func widened(by extra: CGFloat) -> InkStroke {
        InkStroke(points: points, halfWidths: halfWidths.map { $0 + extra / 2 }, isFlat: isFlat)
    }

    /// Upside down around a line across.
    func mirrored(at y: CGFloat) -> InkStroke {
        InkStroke(points: points.map { CGPoint(x: $0.x, y: 2 * y - $0.y) }, halfWidths: halfWidths, isFlat: isFlat)
    }

    /// Partway between two strokes, for a line that moves when the layout changes.
    func mixed(from old: InkStroke, by part: CGFloat) -> InkStroke {
        guard points.count > 1, old.points.count > 1 else { return self }
        let ratio = CGFloat(old.points.count - 1) / CGFloat(points.count - 1)
        let moved = points.indices.map { index -> CGPoint in
            let place = CGFloat(index) * ratio
            let low = min(Int(place), old.points.count - 2)
            return old.points[low].moved(toward: old.points[low + 1], by: place - CGFloat(low)).moved(toward: points[index], by: part)
        }
        return InkStroke(points: moved, halfWidths: halfWidths, isFlat: isFlat)
    }
}

// MARK: - Outline

extension InkStroke {
    /// The filled shape of the stroke, up to a part of its length.
    ///
    /// It is made of straight pieces, too short to see and as few as possible. SwiftUI's renderer gathers the edges of a
    /// whole drawing in blocks of some thousands, and leaves a jagged side on a shape that falls across two of them.
    func path(upTo part: CGFloat = 1) -> CGPath {
        let path = CGMutablePath()
        guard points.count > 1, part > 0 else { return path }
        let reach = min(part, 1) * CGFloat(points.count - 1)
        let whole = min(Int(reach), points.count - 2)
        let rest = reach - CGFloat(whole)
        let tip = points[whole].moved(toward: points[whole + 1], by: rest)
        let spine = Array(points[0 ... whole]) + (rest > 0.02 ? [tip] : [])
        guard spine.count > 1 else { return path }
        let sides = spine.indices.map { index -> (left: CGPoint, right: CGPoint) in
            let (normal, half) = (Self.normal(of: spine, at: index), halfWidths[min(index, halfWidths.count - 1)])
            let point = spine[index]
            return (
                CGPoint(x: point.x + normal.dx * half, y: point.y + normal.dy * half),
                CGPoint(x: point.x - normal.dx * half, y: point.y - normal.dy * half)
            )
        }
        let (first, last) = (spine[0], spine[spine.count - 1])
        let outline = Self.smooth(sides.map(\.left)) + cap(at: last, from: spine[spine.count - 2], half: halfWidths[whole])
            + Self.smooth(sides.map(\.right).reversed()) + cap(at: first, from: spine[1], half: halfWidths[0])
        path.addLines(between: outline)
        path.closeSubpath()
        return path
    }

    /// The round end of a stroke, without the points where it meets the sides.
    private func cap(at end: CGPoint, from before: CGPoint, half: CGFloat) -> [CGPoint] {
        guard !isFlat, half > 0.2 else { return [] }
        let angle = atan2(end.y - before.y, end.x - before.x)
        let count = max(4, min(20, Int(half * 1.8)))
        return (1 ..< count).map { step in
            let turn = angle - .pi / 2 + .pi * CGFloat(step) / CGFloat(count)
            return CGPoint(x: end.x + cos(turn) * half, y: end.y + sin(turn) * half)
        }
    }

    /// Rounds off the corners between samples, and leaves out points that lie on a straight line.
    private static func smooth(_ side: [CGPoint]) -> [CGPoint] {
        guard side.count > 2 else { return side }
        let turns = side.indices.dropFirst().dropLast().flatMap { index -> [CGPoint] in
            let (before, point, after) = (side[index - 1], side[index], side[index + 1])
            let (start, end) = (before.moved(toward: point, by: 0.5), point.moved(toward: after, by: 0.5))
            guard point.distance(toLineFrom: start, to: end) > straightness else { return [start, end] }
            return [0, 0.25, 0.5, 0.75, 1].map { part in
                start.moved(toward: point, by: part).moved(toward: point.moved(toward: end, by: part), by: part)
            }
        }
        return thinned([side[0]] + turns + [side[side.count - 1]])
    }

    /// How far an outline may be from its true curve, in points.
    private static let straightness: CGFloat = 0.03
    private static let longestSkip = 24

    private static func thinned(_ line: [CGPoint]) -> [CGPoint] {
        var (kept, start) = ([line[0]], 0)
        while start < line.count - 1 {
            var end = start + 1
            while end + 1 < line.count, end - start < longestSkip,
                  (start + 1 ... end).allSatisfy({ line[$0].distance(toLineFrom: line[start], to: line[end + 1]) < straightness }) { end += 1 }
            kept.append(line[end])
            start = end
        }
        return kept
    }
}

private extension CGPoint {
    func distance(toLineFrom start: CGPoint, to end: CGPoint) -> CGFloat {
        let length = start.distance(to: end)
        guard length > 0.000_1 else { return distance(to: start) }
        return abs((end.x - start.x) * (start.y - y) - (start.x - x) * (end.y - start.y)) / length
    }
}

// MARK: - The hand

private extension InkStroke {
    static let mostPoints = 320

    /// `lap` is the number of points once around, for a closed shape. The hand then strays the same way on every lap.
    static func inked(_ route: [CGPoint], pen: InkPen, seed: UInt64, lap: Int? = nil) -> InkStroke {
        guard route.count > 1 else { return InkStroke(points: route, halfWidths: route.map { _ in pen.weight / 2 }) }
        let steps = zip(route, route.dropFirst()).reduce(into: [CGFloat(0)]) { $0.append($0[$0.count - 1] + $1.0.distance(to: $1.1)) }
        let total = steps[steps.count - 1]
        // Long waves look sure of themselves, and short ones look nervous.
        let wave = max(140, min(460, total * 0.5))
        let around = lap.map { steps[min($0, steps.count - 1)] }
        let (sway, swell) = (InkNoise(seed: seed, wave: wave, around: around), InkNoise(seed: seed &* 31 &+ 7, wave: wave * 0.7, around: around))
        let swing = min(0.12, 0.7 / pen.weight)
        let points = route.indices.map { index -> CGPoint in
            let hold = pen.isPinned && lap == nil ? smooth(min(steps[index], total - steps[index]) / 16) : 1
            let (normal, away) = (normal(of: route, at: index), sway.value(at: steps[index]) * pen.wobble * hold)
            return CGPoint(x: route[index].x + normal.dx * away, y: route[index].y + normal.dy * away)
        }
        let widths = route.indices.map { index -> CGFloat in
            let normal = normal(of: route, at: index)
            let nib = 1 - nibContrast / 2 + nibContrast * abs(normal.dx * cos(nibAngle) + normal.dy * sin(nibAngle))
            let entry = pen.entry + (1 - pen.entry) * smooth(steps[index] / pen.taper)
            let exit = pen.exit + (1 - pen.exit) * smooth((total - steps[index]) / pen.taper)
            return pen.weight / 2 * nib * (1 + swing * swell.value(at: steps[index])) * entry * exit
        }
        return InkStroke(points: points, halfWidths: widths)
    }

    /// Points to the left of the way the line runs, which is outward on a clockwise loop.
    static func normal(of line: [CGPoint], at index: Int) -> CGVector {
        let (before, after) = (line[max(index - 1, 0)], line[min(index + 1, line.count - 1)])
        let length = max(before.distance(to: after), 0.0001)
        return CGVector(dx: (after.y - before.y) / length, dy: (before.x - after.x) / length)
    }

    static func smooth(_ value: CGFloat) -> CGFloat {
        let part = max(0, min(1, value))
        return part * part * (3 - 2 * part)
    }

    static func clockwise(_ ring: ArraySlice<CGPoint>) -> [CGPoint] {
        let area = zip(ring, ring.dropFirst()).reduce(CGFloat(0)) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }
        return area >= 0 ? Array(ring) : ring.reversed()
    }

    static func resampled(_ line: [CGPoint], spacing: CGFloat) -> [CGPoint] {
        let lengths = zip(line, line.dropFirst()).map { $0.distance(to: $1) }
        let total = lengths.reduce(0, +)
        guard total > 0.01, let first = line.first, let last = line.last else { return line }
        let count = max(3, min(mostPoints, Int((total / spacing).rounded(.up))))
        var (result, piece, passed) = ([first], 0, CGFloat(0))
        for step in 1 ..< count {
            let goal = total * CGFloat(step) / CGFloat(count)
            while piece < lengths.count - 1, passed + lengths[piece] < goal {
                passed += lengths[piece]
                piece += 1
            }
            result.append(line[piece].moved(toward: line[piece + 1], by: (goal - passed) / max(lengths[piece], 0.0001)))
        }
        return result + [last]
    }
}

/// Two slow waves on top of each other, from -1 to 1.
private struct InkNoise {
    let first: CGFloat
    let second: CGFloat
    let wave: CGFloat
    let overtone: CGFloat

    /// `around` is the length of a closed line, which then holds a whole number of waves.
    init(seed: UInt64, wave: CGFloat, around: CGFloat?) {
        let mixed = (seed ^ (seed >> 29)) &* 0x9E37_79B9_7F4A_7C15
        first = CGFloat(mixed % 6283) / 1000
        second = CGFloat((mixed >> 20) % 6283) / 1000
        let own = wave * (0.85 + 0.3 * CGFloat((mixed >> 40) % 100) / 100)
        self.wave = around.map { $0 / max(1, ($0 / own).rounded()) } ?? own
        overtone = around == nil ? 2.1 : 2
    }

    func value(at place: CGFloat) -> CGFloat {
        0.84 * sin(place / wave * 2 * .pi + first) + 0.16 * sin(place / wave * 2 * .pi * overtone + second)
    }
}

/// Swift's own hashes change with every launch, and a drawing should not.
func inkSeed(_ text: String) -> UInt64 {
    text.utf8.reduce(0xCBF2_9CE4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
}

extension CGPath {
    /// The corners of the path with its curves broken into short lines.
    var corners: [CGPoint] {
        var points: [CGPoint] = []
        flattened(threshold: 0.2).applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: points.append(element.pointee.points[0])
            default: break
            }
        }
        return points
    }
}
