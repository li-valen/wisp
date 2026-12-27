import CoreGraphics
#if canImport(WispCore)
@testable import WispCore
#endif

/// The same numbers in every run.
struct Dice: RandomNumberGenerator {
    private var state: UInt64

    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state &* 0x2545_F491_4F6C_DD1D
    }

    mutating func between(_ low: CGFloat, _ high: CGFloat) -> CGFloat { .random(in: low ... high, using: &self) }

    /// About as often above as below zero, and seldom farther than twice the width.
    mutating func around(_ width: CGFloat) -> CGFloat {
        let sum = (0 ..< 6).reduce(CGFloat(0)) { total, _ in total + between(-1, 1) }
        return sum / 6 * 1.75 * width
    }
}

/// Ways of the pointer as a hand makes them, read 60 times a second.
enum HandPath {
    static let rate = 60.0

    /// Goes along a line in this many seconds: slow at both ends, and never quite on the line.
    static func along(_ line: [CGPoint], seconds: Double, from start: Double = 0, tremble: CGFloat = 1, seed: UInt64 = 1) -> [PointerSample] {
        var dice = Dice(seed)
        let count = max(Int(seconds * rate), 2)
        let marks = zip(line, line.dropFirst()).reduce(into: [CGFloat(0)]) { $0.append($0[$0.count - 1] + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y)) }
        let length = marks[marks.count - 1]
        var drift = CGVector.zero
        return (0 ... count).map { step in
            let t = CGFloat(step) / CGFloat(count)
            let goal = length * (0.35 * t + 0.65 * t * t * (3 - 2 * t))
            let next = min(marks.firstIndex { $0 >= goal } ?? marks.count - 1, line.count - 1)
            let before = max(next - 1, 0)
            let part = next == before ? 0 : (goal - marks[before]) / max(marks[next] - marks[before], 0.001)
            // Slow swings of the hand, and the whole points that macOS reports.
            drift = CGVector(dx: drift.dx * 0.9 + dice.around(tremble) * 0.4, dy: drift.dy * 0.9 + dice.around(tremble) * 0.4)
            return PointerSample(CGPoint(
                x: (line[before].x + (line[next].x - line[before].x) * part + drift.dx).rounded(),
                y: (line[before].y + (line[next].y - line[before].y) * part + drift.dy).rounded()
            ), at: start + seconds * Double(t))
        }
    }

    /// An oval by hand. `sweep` is in degrees, and more than 360 runs on past the start. The hand comes back a little off, and
    /// `lumps` is how far it strays from the oval on the way, both as a part of the width.
    static func oval(
        _ box: CGRect, from angle: CGFloat = 100, sweep: CGFloat = 352, clockwise: Bool = false, off: CGFloat = 0.06, lumps: CGFloat = 0.04
    ) -> [CGPoint] {
        (0 ... 90).map { step in
            let part = CGFloat(step) / 90
            let turn = (angle + (clockwise ? -1 : 1) * sweep * part) * .pi / 180
            let reach = 1 + off * (part - 0.5) + lumps * (cos(2 * turn + angle) + sin(3 * turn + 2 * angle))
            return CGPoint(x: box.midX + cos(turn) * box.width / 2 * reach, y: box.midY + sin(turn) * box.height / 2 * reach)
        }
    }

    /// A box with round corners, begun `start` corners after the top left one.
    static func roundedBox(_ box: CGRect, radius: CGFloat, start: Double = 0.5) -> [CGPoint] {
        let corners = [(box.maxX, box.maxY, 90.0), (box.maxX, box.minY, 0), (box.minX, box.minY, -90), (box.minX, box.maxY, -180)]
        let ring = corners.flatMap { x, y, angle -> [CGPoint] in
            let middle = CGPoint(x: x + (x == box.maxX ? -radius : radius), y: y + (y == box.maxY ? -radius : radius))
            return stride(from: 0, through: 90, by: 15).map { step in
                let turn = (angle - Double(step)) * .pi / 180
                return CGPoint(x: middle.x + cos(turn) * radius, y: middle.y + sin(turn) * radius)
            }
        }
        // Straight sides get points of their own, so that it can begin anywhere.
        let full = zip(ring, Array(ring.dropFirst()) + [ring[0]]).flatMap { a, b in (0 ..< 10).map { between(a, b, CGFloat($0) / 10) } }
        let first = Int((start + 3).truncatingRemainder(dividingBy: 4) / 4 * Double(full.count))
        return Array(full[first...] + full[...first])
    }

    static func between(_ a: CGPoint, _ b: CGPoint, _ part: CGFloat) -> CGPoint {
        CGPoint(x: a.x + (b.x - a.x) * part, y: a.y + (b.y - a.y) * part)
    }

    /// Goes to and fro in a flat oval this many points high, as a hand does that is not quite steady.
    static func openScrub(from left: CGPoint, width: CGFloat, opening: CGFloat, passes: Int) -> [CGPoint] {
        (0 ... passes * 40).map { step in
            let turn = .pi + CGFloat(step) / 40 * .pi
            return CGPoint(x: left.x + width / 2 + cos(turn) * width / 2, y: left.y + sin(turn) * opening / 2)
        }
    }

    /// Goes to and fro along a line of text.
    static func scrub(from left: CGPoint, width: CGFloat, passes: Int, rise: CGFloat = 0) -> [CGPoint] {
        (0 ... passes).map { CGPoint(x: left.x + ($0 % 2 == 0 ? 0 : width), y: left.y + CGFloat($0) * rise) }
    }
}
