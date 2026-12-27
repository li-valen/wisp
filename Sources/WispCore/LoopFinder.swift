import CoreGraphics

/// Finds the place where one stroke of the pointer comes back to itself.
///
/// The limits were tried on made-up hands and on made-up wandering, see the tests. A careless circle has to count, and a pointer
/// that happens to cross its own way must not.
struct LoopFinder: Sendable {
    private enum Limits {
        static let width: CGFloat = 24
        /// Anything flatter goes around nothing: it is a scrub.
        static let height: CGFloat = 13
        /// How far apart the ends may be, as a part of the width.
        static let gap: CGFloat = 1 / 3
        /// A loop that has closed is only given up for one that closes better by this much, or it would take in the way out.
        static let betterGap: CGFloat = 0.02
        /// The length of a loop, measured against the way around its box. More means that it runs to and fro.
        static let length: ClosedRange<CGFloat> = 0.6 ... 1.12
        /// The part of its box that a loop fills. A circle fills 0.79. The way between three things never fills more than half.
        static let fullness: CGFloat = 0.68
        /// The seconds that a loop may take: some to think, and some for each point of its length. Whoever goes around one symbol of
        /// a formula while talking is slow.
        static let thinking = 2.5, perPoint = 1.0 / 250, longest = 5.0
        /// A loop is complete once the pointer has gone on by this part of its width, or this many points.
        static let goingOn: CGFloat = 0.12, leastGoingOn: CGFloat = 10
        /// What the pointer turns by in all, in degrees.
        static let turning: ClosedRange<CGFloat> = 300 ... 430
        /// How uneven the way around may be: the farthest reach from the middle against the nearest one, 1 for any oval. An open
        /// end counts as uneven, too, so a loop is either a little careless or a little open.
        static let unevenness: CGFloat = 1.4, openness: CGFloat = 0.6
        /// No corner of a loop is sharper than that of a box, in degrees within this part of its length. Flat ones turn at once.
        static let corner: CGFloat = 100, cornerLength: CGFloat = 0.08, flatness: CGFloat = 2.5
        /// A box that is begun in a corner never turns that last one, and a flat loop begun at one end turns only at the other.
        static let boxFullness: CGFloat = 0.85, boxTurning: CGFloat = 255, flatTurning: CGFloat = 200
        /// The corners of a box reach farther out.
        static let boxUnevenness: CGFloat = 1.55
    }

    private struct Step {
        let place: CGPoint
        let time: Double
        /// The length, and the area swept around the first place, both up to here.
        let walked: CGFloat
        let swept: CGFloat
    }

    private struct Closing {
        let width: CGFloat
        let gap: CGFloat
        let walked: CGFloat
        let mark: PointerMark
    }

    private var steps: [Step] = []
    private var closing: Closing?

    /// The best loop so far, which may still get better.
    var closed: PointerMark? { closing?.mark }

    /// Returns a loop once the pointer has left it.
    mutating func feed(_ sample: PointerSample) -> PointerMark? {
        let step = step(to: sample)
        steps.append(step)
        if let better = closing(at: step) {
            closing = better
            return nil
        }
        guard let closing else { return nil }
        let isLeft = step.walked - closing.walked > max(closing.width * Limits.goingOn, Limits.leastGoingOn)
        return isLeft ? closing.mark : nil
    }

    private func step(to sample: PointerSample) -> Step {
        guard let last = steps.last, let origin = steps.first?.place else {
            return Step(place: sample.place, time: sample.time, walked: 0, swept: 0)
        }
        return Step(
            place: sample.place, time: sample.time, walked: last.walked + last.place.gap(to: sample.place),
            swept: last.swept + CGVector(origin, last.place).cross(CGVector(origin, sample.place)) / 2
        )
    }

    /// Goes back along the stroke to every place that the pointer has come near again. This runs 60 times a second, so only what
    /// costs next to nothing is looked at for each of them.
    private func closing(at now: Step) -> Closing? {
        guard let origin = steps.first?.place else { return nil }
        var (left, right, low, high) = (now.place.x, now.place.x, now.place.y, now.place.y)
        var (best, found) = (closing.map { $0.gap - Limits.betterGap } ?? Limits.gap.nextUp, Closing?.none)
        for index in steps.indices.dropLast().reversed() {
            let start = steps[index]
            let seconds = now.time - start.time
            guard seconds <= Limits.longest else { break }
            (left, right) = (min(left, start.place.x), max(right, start.place.x))
            (low, high) = (min(low, start.place.y), max(high, start.place.y))
            let size = CGSize(width: right - left, height: high - low)
            let width = max(size.width, size.height)
            guard width >= Limits.width, min(size.width, size.height) >= Limits.height else { continue }
            let (gap, length) = (start.place.gap(to: now.place) / width, now.walked - start.walked)
            guard gap < best, Limits.length.contains(length / (2 * (size.width + size.height))),
                  seconds <= Limits.thinking + Double(length) * Limits.perPoint else { continue }
            let area = now.swept - start.swept + CGVector(origin, now.place).cross(CGVector(origin, start.place)) / 2
            let line = steps[index...].lazy.map(\.place)
            guard abs(area) >= Limits.fullness * size.width * size.height, Self.isLoop(Array(line), size: size, gap: gap) else { continue }
            (best, found) = (gap, Closing(width: width, gap: gap, walked: now.walked, mark: .loop(Array(line))))
        }
        return found
    }

    private static func isLoop(_ line: [CGPoint], size: CGSize, gap: CGFloat) -> Bool {
        let (short, long) = (min(size.width, size.height), max(size.width, size.height))
        let (isBox, isFlat) = (abs(line.area) >= Limits.boxFullness * short * long, long > short * Limits.flatness)
        guard line.unevenness + gap * Limits.openness <= (isBox ? Limits.boxUnevenness : Limits.unevenness) else { return false }
        // Coarse enough that a tremble does not count as a turn, and fine enough for the ends of a flat loop.
        let length = line.length
        let spacing = max(PointerPath.smallestStep, min(short / 2, length / 24))
        let turns = line.resampled(spacing: spacing).turns.map { $0 * 180 / .pi }
        let needed = isFlat ? Limits.flatTurning : isBox ? Limits.boxTurning : Limits.turning.lowerBound
        guard (needed ... Limits.turning.upperBound).contains(abs(turns.reduce(0, +))) else { return false }
        let reach = max(Int((length * Limits.cornerLength / spacing).rounded()), 1)
        return isFlat || turns.indices.dropLast(reach - 1).allSatisfy { abs(turns[$0 ..< $0 + reach].reduce(0, +)) <= Limits.corner }
    }
}
