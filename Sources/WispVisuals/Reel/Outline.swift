import Foundation

/// Shapes as rings or lines of evenly spaced spots, so that one can turn into another.
public enum Outline {
    /// Which spot of one shape goes to which of the other, so that the way is short and nothing turns inside out.
    struct Match: Equatable, Sendable {
        var shift = 0
        var isReversed = false
    }

    static let count = 96
    private static let smoothSteps = 12

    /// Nil for what has no outline.
    static func spots(of form: StageForm) -> (spots: [Spot], isClosed: Bool)? {
        switch form {
        case let .line(spots), let .outline(spots, false): return (even(spots, isClosed: false), false)
        case let .arrow(from, to): return (even([from, to], isClosed: false), false)
        case let .path(spots): return (even(smooth(spots, isClosed: false), isClosed: false), false)
        case let .polygon(spots), let .outline(spots, true): return (even(spots, isClosed: true), true)
        case let .blob(spots): return (even(smooth(spots, isClosed: true), isClosed: true), true)
        case .oval: return (even(ring(form), isClosed: true), true)
        case let .trail(trail):
            let spots = trail.spots(at: (0 ... count * 2).map { trail.from + (trail.to - trail.from) * Double($0) / Double(count * 2) }).filter(\.isFinite)
            let isClosed = spots.first.map { $0.distance(to: spots[spots.count - 1]) < 1e-6 } ?? false
            return (even(isClosed ? Array(spots.dropLast()) : spots, isClosed: isClosed), isClosed)
        case .number, .dot, .angle, .graph, .contour, .field, .area, .bars, .text, .plane, .span, .stamp: return nil
        }
    }

    /// An oval as many spots, counterclockwise from the end of its first half axis.
    public static func ring(_ form: StageForm, count: Int = 96) -> [Spot] {
        guard case let .oval(center, first, second) = form else { return [] }
        return (0 ..< count).map { index in
            let turn = 2 * Double.pi * Double(index) / Double(count)
            return center + first * cos(turn) + second * sin(turn)
        }
    }

    /// A smooth line through all the spots, exactly. Where they are close together it bends less, so it makes no loops.
    public static func smooth(_ spots: [Spot], isClosed: Bool) -> [Spot] {
        guard spots.count > 2 else { return spots }
        let last = spots.count - 1
        func spot(_ index: Int) -> Spot {
            if isClosed { return spots[(index + spots.count) % spots.count] }
            if index < 0 { return spots[0] * 2 - spots[1] }
            return index > last ? spots[last] * 2 - spots[last - 1] : spots[index]
        }
        let pieces = (0 ..< (isClosed ? spots.count : last)).flatMap { index in
            piece(spot(index - 1), spot(index), spot(index + 1), spot(index + 2))
        }
        return isClosed ? pieces : pieces + [spots[last]]
    }

    /// From the second of four spots to the third, by the centripetal rule of Catmull and Rom.
    private static func piece(_ a: Spot, _ b: Spot, _ c: Spot, _ d: Spot) -> [Spot] {
        func knot(_ from: Spot, _ to: Spot) -> Double { max(from.distance(to: to).squareRoot(), 1e-9) }
        let (t1, t2, t3) = (knot(a, b), knot(a, b) + knot(b, c), knot(a, b) + knot(b, c) + knot(c, d))
        return (0 ..< smoothSteps).map { step in
            let t = t1 + (t2 - t1) * Double(step) / Double(smoothSteps)
            func mix(_ p: Spot, _ q: Spot, _ from: Double, _ to: Double) -> Spot { p * ((to - t) / (to - from)) + q * ((t - from) / (to - from)) }
            let (ab, bc, cd) = (mix(a, b, 0, t1), mix(b, c, t1, t2), mix(c, d, t2, t3))
            return mix(mix(ab, bc, 0, t2), mix(bc, cd, t1, t3), t1, t2)
        }
    }

    static func even(_ spots: [Spot], isClosed: Bool) -> [Spot] {
        guard let first = spots.first else { return [] }
        let route = isClosed ? spots + [first] : spots
        let lengths = zip(route, route.dropFirst()).map { $0.distance(to: $1) }
        let total = lengths.reduce(0, +)
        guard total > 0 else { return Array(repeating: first, count: count) }
        var (result, piece, passed) = ([Spot](), 0, 0.0)
        for step in 0 ..< count {
            let goal = total * Double(step) / Double(isClosed ? count : count - 1)
            while piece < lengths.count - 1, passed + lengths[piece] < goal {
                passed += lengths[piece]
                piece += 1
            }
            result.append(route[piece].mixed(with: route[piece + 1], by: min(1, (goal - passed) / max(lengths[piece], 1e-12))))
        }
        return result
    }

    // MARK: - From one to another

    static func match(from start: StageForm, to end: StageForm) -> Match? {
        guard let first = spots(of: start), let last = spots(of: end) else { return nil }
        // An open line keeps its first end. A ring may start anywhere and run either way.
        guard first.isClosed, last.isClosed else { return Match() }
        let options = [false, true].flatMap { isReversed in (0 ..< count).map { Match(shift: $0, isReversed: isReversed) } }
        let (from, to) = (centered(first.spots), centered(last.spots))
        func way(_ match: Match) -> Double { from.indices.reduce(0) { $0 + pow(from[place(of: $1, match)].distance(to: to[$1]), 2) } }
        return options.map { ($0, way($0)) }.min { $0.1 < $1.1 }?.0
    }

    static func mixed(from start: StageForm, to end: StageForm, by part: Double, _ match: Match) -> StageForm? {
        guard let first = spots(of: start), let last = spots(of: end) else { return nil }
        let spots = last.spots.indices.map { first.spots[place(of: $0, match)].mixed(with: last.spots[$0], by: part) }
        return .outline(spots, isClosed: first.isClosed && last.isClosed)
    }

    private static func place(of index: Int, _ match: Match) -> Int { ((match.isReversed ? count - 1 - index : index) + match.shift) % count }

    private static func centered(_ spots: [Spot]) -> [Spot] {
        let middle = spots.reduce(.origin, +) / Double(max(spots.count, 1))
        return spots.map { $0 - middle }
    }
}
