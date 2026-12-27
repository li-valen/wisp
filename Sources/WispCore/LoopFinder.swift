import CoreGraphics

/// Finds the place where one stroke of the pointer comes back to itself.
struct LoopFinder: Sendable {
    private enum Limits {
        static let width: CGFloat = 24
        /// Anything flatter goes around nothing: it is a scrub.
        static let height: CGFloat = 13
        /// How far apart the ends may be, as a part of the width.
        static let gap: CGFloat = 1 / 3
        static let turning: CGFloat = 300 * .pi / 180
        /// A box that is begun in a corner never turns that last corner. It has to close better instead.
        static let lastCorner: CGFloat = 45 * .pi / 180
        static let cornerGap: CGFloat = 0.2
        /// The part of its own box that a loop fills. A triangle, the way between three things, never fills more than half.
        static let fullness: CGFloat = 0.55
        /// The length of a loop, measured against the way around its box. More means that it runs to and fro.
        static let length: ClosedRange<CGFloat> = 0.6 ... 1.12
        /// The seconds that a loop may take: some to think, and some for each point of its length.
        static let thinking = 1.0, perPoint = 1.0 / 250, longest = 5.0
        /// A loop is complete once the pointer has gone on by this part of its width, or this many points.
        static let goingOn: CGFloat = 0.12, leastGoingOn: CGFloat = 10
        /// How much of the way around its middle may lead backward.
        static let backward: CGFloat = 0.06
    }

    private struct Step {
        let sample: PointerSample
        /// The length and the area swept around the first place, both up to here.
        let walked: CGFloat
        let swept: CGFloat
    }

    private struct Closing {
        let end: Int
        let gap: CGFloat
        let width: CGFloat
        let mark: PointerMark
    }

    private var steps: [Step] = []
    private var closing: Closing?

    /// The best loop so far, which may still get better.
    var closed: PointerMark? { closing?.mark }

    /// Returns a loop when the pointer has left it.
    mutating func feed(_ sample: PointerSample) -> PointerMark? {
        steps.append(next(sample))
        if let better = bestClosing() {
            closing = better
            return nil
        }
        guard let closing, let now = steps.last else { return nil }
        let goneOn = now.walked - steps[closing.end].walked
        return goneOn > max(closing.width * Limits.goingOn, Limits.leastGoingOn) ? closing.mark : nil
    }

    private func next(_ sample: PointerSample) -> Step {
        guard let last = steps.last, let origin = steps.first?.sample.place else { return Step(sample: sample, walked: 0, swept: 0) }
        let (from, to) = (CGVector(origin, last.sample.place), CGVector(origin, sample.place))
        return Step(
            sample: sample, walked: last.walked + last.sample.place.gap(to: sample.place), swept: last.swept + from.cross(to) / 2
        )
    }

    /// Goes back along the stroke to every place that the pointer has come near again. Only what costs next to nothing is
    /// looked at for each of them.
    private func bestClosing() -> Closing? {
        guard let now = steps.last, let origin = steps.first?.sample.place else { return nil }
        let here = now.sample.place
        var (box, best) = (CGRect(origin: here, size: .zero), closing?.gap ?? Limits.gap.nextUp)
        var found: Closing?
        for index in steps.indices.dropLast().reversed() {
            let start = steps[index]
            box = box.union(CGRect(origin: start.sample.place, size: .zero))
            guard now.sample.time - start.sample.time <= Limits.longest else { break }
            let width = max(box.width, box.height)
            let gap = start.sample.place.gap(to: here) / max(width, 1)
            guard gap < best, width >= Limits.width, min(box.width, box.height) >= Limits.height else { continue }
            let length = now.walked - start.walked
            let area = now.swept - start.swept + CGVector(origin, here).cross(CGVector(origin, start.sample.place)) / 2
            guard Limits.length.contains(length / (2 * (box.width + box.height))), abs(area) >= Limits.fullness * box.width * box.height,
                  now.sample.time - start.sample.time <= Limits.thinking + Double(length) * Limits.perPoint else { continue }
            let line = steps[index...].map(\.sample.place)
            guard Self.isLoop(line, box: box, gap: gap) else { continue }
            (best, found) = (gap, Closing(end: steps.count - 1, gap: gap, width: width, mark: .loop(line)))
        }
        return found
    }

    private static func isLoop(_ line: [CGPoint], box: CGRect, gap: CGFloat) -> Bool {
        let length = line.length
        // Coarse enough that a tremble does not count as a turn, and fine enough for the ends of a flat loop.
        let spacing = max(PointerPath.smallestStep, min(min(box.width, box.height) / 2, length / 24))
        let coarse = line.resampled(spacing: spacing)
        let needed = gap <= Limits.cornerGap ? Limits.turning - Limits.lastCorner : Limits.turning
        guard abs(coarse.turning) >= needed else { return false }
        return backwardPart(of: coarse, around: CGPoint(x: box.midX, y: box.midY)) <= Limits.backward
    }

    /// The part of the way around a middle that leads back.
    private static func backwardPart(of line: [CGPoint], around middle: CGPoint) -> CGFloat {
        let turns = zip(line, line.dropFirst()).map { CGVector(middle, $0).turn(to: CGVector(middle, $1)) }
        let (sum, total) = (abs(turns.reduce(0, +)), turns.reduce(0) { $0 + abs($1) })
        return total > 0 ? (total - sum) / 2 / total : 1
    }
}
