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
    static func line(_ route: [CGPoint], pen: InkPen, spacing: CGFloat = 5, seed: UInt64) -> InkStroke {
        inked(resampled(route, spacing: spacing), pen: pen, seed: seed)
    }

    /// A closed shape, drawn clockwise from the top left. The end runs a little past the start, as a hand does.
    static func loop(_ outline: [CGPoint], pen: InkPen, overshoot: CGFloat = 8, drift: CGFloat = 1.1, seed: UInt64) -> InkStroke {
        let ring = clockwise(resampled(outline + outline.prefix(1), spacing: 4).dropLast())
        guard ring.count > 3 else { return line(outline, pen: pen, seed: seed) }
        let box = ring.reduce(CGRect(origin: ring[0], size: .zero)) { $0.including($1) }
        let share = 0.14 + 0.16 * CGFloat(seed % 97) / 97
        let corner = CGPoint(x: box.minX + box.width * share, y: box.minY)
        let first = ring.indices.min { ring[$0].distance(to: corner) < ring[$1].distance(to: corner) } ?? 0
        let extra = max(2, Int(overshoot / 4))
        let route = (0 ... ring.count + extra).map { ring[(first + $0) % ring.count] }
        let stroke = inked(route, pen: pen, seed: seed)
        let from = CGFloat(route.count - extra * 2)
        let points = stroke.points.indices.map { index -> CGPoint in
            let past = max(0, CGFloat(index) - from) / CGFloat(extra * 2)
            guard past > 0 else { return stroke.points[index] }
            let normal = normal(of: route, at: index)
            return CGPoint(x: stroke.points[index].x + normal.dx * past * drift, y: stroke.points[index].y + normal.dy * past * drift)
        }
        return InkStroke(points: points, halfWidths: stroke.halfWidths)
    }

    /// The same center line drawn thicker, for the casing under it.
    func widened(by extra: CGFloat) -> InkStroke {
        InkStroke(points: points, halfWidths: halfWidths.map { $0 + extra / 2 }, isFlat: isFlat)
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
    private static let longestPiece = 48

    /// The filled shapes of the stroke, up to a part of its length. They overlap a little, so the color must be opaque.
    ///
    /// A loop crosses its own start, and CoreGraphics gives up on smooth edges for a shape that overlaps itself. That is
    /// why a long stroke comes in pieces.
    func paths(upTo part: CGFloat = 1) -> [CGPath] {
        guard points.count > Self.longestPiece else { return [path(upTo: part)] }
        let last = points.count - 1
        let count = (last + Self.longestPiece - 1) / Self.longestPiece
        let reach = max(0, min(1, part)) * CGFloat(last)
        return (0 ..< count).compactMap { piece in
            let (low, high) = (max(0, last * piece / count - 1), last * (piece + 1) / count)
            guard reach > CGFloat(low) else { return nil }
            let slice = InkStroke(points: Array(points[low ... high]), halfWidths: Array(halfWidths[low ... high]), isFlat: isFlat)
            return slice.path(upTo: (reach - CGFloat(low)) / CGFloat(high - low))
        }
    }

    private func path(upTo part: CGFloat) -> CGPath {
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
        path.move(to: sides[0].left)
        Self.addSmooth(sides.map(\.left), to: path)
        addCap(at: spine[spine.count - 1], from: spine[spine.count - 2], half: halfWidths[whole], to: sides[spine.count - 1].right, in: path)
        Self.addSmooth(sides.map(\.right).reversed(), to: path)
        addCap(at: spine[0], from: spine[1], half: halfWidths[0], to: sides[0].left, in: path)
        path.closeSubpath()
        return path
    }

    private func addCap(at end: CGPoint, from before: CGPoint, half: CGFloat, to side: CGPoint, in path: CGMutablePath) {
        guard !isFlat else { return path.addLine(to: side) }
        let length = max(before.distance(to: end), 0.001)
        let (dx, dy) = ((end.x - before.x) / length * half * 1.33, (end.y - before.y) / length * half * 1.33)
        let start = path.currentPoint
        path.addCurve(
            to: side, control1: CGPoint(x: start.x + dx, y: start.y + dy), control2: CGPoint(x: side.x + dx, y: side.y + dy)
        )
    }

    /// Runs through the midpoints, which rounds off the corners between samples.
    private static func addSmooth(_ side: [CGPoint], to path: CGMutablePath) {
        for (point, next) in zip(side, side.dropFirst()).dropFirst() {
            path.addQuadCurve(to: point.moved(toward: next, by: 0.5), control: point)
        }
        if let last = side.last { path.addLine(to: last) }
    }
}

// MARK: - The hand

private extension InkStroke {
    static func inked(_ route: [CGPoint], pen: InkPen, seed: UInt64) -> InkStroke {
        guard route.count > 1 else { return InkStroke(points: route, halfWidths: route.map { _ in pen.weight / 2 }) }
        let steps = zip(route, route.dropFirst()).reduce(into: [CGFloat(0)]) { $0.append($0[$0.count - 1] + $1.0.distance(to: $1.1)) }
        let total = steps[steps.count - 1]
        // Long waves look sure of themselves, and short ones look nervous.
        let wave = max(130, min(420, total * 0.42))
        let (sway, swell) = (InkNoise(seed: seed, wave: wave), InkNoise(seed: seed &* 31 &+ 7, wave: wave * 0.7))
        let swing = min(0.12, 0.7 / pen.weight)
        let points = route.indices.map { index -> CGPoint in
            let hold = pen.isPinned ? smooth(min(steps[index], total - steps[index]) / 16) : 1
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
        let count = max(3, min(400, Int((total / spacing).rounded(.up))))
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

    init(seed: UInt64, wave: CGFloat) {
        let mixed = (seed ^ (seed >> 29)) &* 0x9E37_79B9_7F4A_7C15
        first = CGFloat(mixed % 6283) / 1000
        second = CGFloat((mixed >> 20) % 6283) / 1000
        self.wave = wave * (0.85 + 0.3 * CGFloat((mixed >> 40) % 100) / 100)
    }

    func value(at place: CGFloat) -> CGFloat {
        0.78 * sin(place / wave * 2 * .pi + first) + 0.22 * sin(place / wave * 2 * .pi * 2.1 + second)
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
