import CoreGraphics
#if canImport(WispCore)
@testable import WispCore
#endif

/// Made-up ways of a pointer that means nothing: what a hand does while its owner talks.
enum RandomWalk: CaseIterable {
    /// From one thing to the next, with a look at each.
    case errands
    /// Slowly about, without an aim.
    case wander
    /// Briskly about, in long swings or short ones.
    case restless
    /// A hand that rests, and pushes the mouse away now and then.
    case resting

    static let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    func samples(seconds: Double, seed: UInt64) -> [PointerSample] {
        var dice = Dice(seed)
        let start = CGPoint(x: dice.between(200, 1300), y: dice.between(150, 850))
        switch self {
        case .errands: return Self.legs(from: start, seconds: seconds, reach: 40 ... 600, pause: 0 ... 0.6, &dice)
        case .wander: return Self.drifting(from: start, seconds: seconds, speed: 20 ... 140, memory: 0.2 ... 1, &dice)
        case .restless: return Self.drifting(from: start, seconds: seconds, speed: 200 ... 900, memory: 0.1 ... 0.6, &dice)
        case .resting: return Self.legs(from: start, seconds: seconds, reach: 2 ... 60, pause: 0.1 ... 1.2, &dice)
        }
    }

    /// Straight moves that slow down at both ends, each to a place not too far away.
    private static func legs(
        from start: CGPoint, seconds: Double, reach: ClosedRange<CGFloat>, pause: ClosedRange<CGFloat>, _ dice: inout Dice
    ) -> [PointerSample] {
        var (samples, place, time) = ([PointerSample](), start, 0.0)
        while time < seconds {
            let (angle, distance) = (dice.between(0, 2 * .pi), dice.between(reach.lowerBound, reach.upperBound))
            let goal = inside(CGPoint(x: place.x + cos(angle) * distance, y: place.y + sin(angle) * distance))
            let bow = dice.between(-0.12, 0.12)
            let middle = CGPoint(
                x: (place.x + goal.x) / 2 - (goal.y - place.y) * bow, y: (place.y + goal.y) / 2 + (goal.x - place.x) * bow
            )
            let took = Double(0.15 + 0.12 * log2(1 + distance / 20) * dice.between(0.7, 1.5))
            samples += HandPath.along([place, middle, goal], seconds: took, from: time, seed: dice.next())
            place = goal
            let wait = Double(dice.between(pause.lowerBound, pause.upperBound))
            samples += stride(from: time + took + 1 / HandPath.rate, to: time + took + wait, by: 1 / HandPath.rate).map {
                PointerSample(CGPoint(x: place.x + dice.around(0.8).rounded(), y: place.y + dice.around(0.8).rounded()), at: $0)
            }
            time += took + wait
        }
        return samples.filter { $0.time <= seconds }
    }

    /// Pushed about at random. Each push is forgotten after `memory` seconds, and the pointer moves at about this speed.
    private static func drifting(
        from start: CGPoint, seconds: Double, speed: ClosedRange<CGFloat>, memory: ClosedRange<CGFloat>, _ dice: inout Dice
    ) -> [PointerSample] {
        let pace = dice.between(speed.lowerBound, speed.upperBound)
        let keep = exp(-1 / (dice.between(memory.lowerBound, memory.upperBound) * rate))
        // `around` has a spread of 0.41 times its width.
        let push = pace / 2.0.squareRoot() * (1 - keep * keep).squareRoot() / 0.41
        var (place, way) = (start, CGVector(dx: dice.around(pace * 1.7), dy: dice.around(pace * 1.7)))
        return (0 ... Int(seconds * HandPath.rate)).map { step in
            way = CGVector(dx: way.dx * keep + dice.around(push), dy: way.dy * keep + dice.around(push))
            place = inside(CGPoint(x: place.x + way.dx / rate, y: place.y + way.dy / rate))
            return PointerSample(CGPoint(x: place.x.rounded(), y: place.y.rounded()), at: Double(step) / HandPath.rate)
        }
    }

    private static let rate = CGFloat(HandPath.rate)

    private static func inside(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, screen.minX), screen.maxX), y: min(max(point.y, screen.minY), screen.maxY))
    }
}
