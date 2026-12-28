import CoreGraphics
import WispVisuals

/// Where a curve ends in the middle of the paper, jumps, runs away or misses a point.
extension CurveTracer {
    private enum Break {
        /// Halving a gap this often leaves nothing of it.
        static let halvings = 60
        /// Two samples this close belong together.
        static let calm: CGFloat = 2
        /// How far beside a missing point the curve is asked where it should be, in points. Nearer than that, formulas such as (1-cos(x))/x^2
        /// lose their digits.
        static let near = 0.05, further = 0.4
        static let mostTests = 80
        /// With more or shorter pieces than this, the rings would hide the curve.
        static let mostPieces = 14, shortest: CGFloat = 24
    }

    /// The end of one piece and the start of the next one, as far as there are any.
    private struct Gap {
        var before: CGPoint?
        var after: CGPoint?
        var rings: [CGPoint] = []
        var stops: [CGPoint] = []
    }

    /// The samples as pieces, with every break looked at closely.
    func joined(_ samples: [Sample]) -> TracedCurve {
        var (curve, piece, tests) = (TracedCurve(), [CGPoint](), 0)
        func close() {
            // A jump right at the end leaves nothing but a point.
            if zip(piece, piece.dropFirst()).contains(where: { $0.distance(to: $1) > 0.01 }) { curve.pieces.append(piece) }
            piece = []
        }
        func cut(_ gap: Gap) {
            if let before = gap.before { piece.append(before) }
            close()
            if let after = gap.after { piece.append(after) }
            curve.rings += gap.rings
            // A value between the two sides of a jump is met from both.
            curve.stops += gap.stops.filter { stop in !curve.stops.contains { $0.distance(to: stop) < 1 } }
        }
        for index in samples.indices {
            let (sample, last) = (samples[index], index > 0 ? samples[index - 1] : nil)
            guard sample.isReal else {
                if let last, last.isReal { cut(missing(last, sample, index + 1 < samples.count ? samples[index + 1] : nil)) }
                continue
            }
            if let last, !last.isReal, piece.isEmpty { piece.append(border(sample, last).place) }
            if let last, last.isReal, tests < Break.mostTests, last.place.distance(to: sample.place) > Fine.longest, isSeen(last.place, sample.place) {
                tests += 1
                if let gap = jump(last, sample) { cut(gap) }
            }
            piece.append(sample.place)
        }
        close()
        let isShort = curve.pieces.dropFirst().dropLast().contains { $0[0].distance(to: $0[$0.count - 1]) < Break.shortest }
        return isShort || curve.pieces.count > Break.mostPieces ? TracedCurve(pieces: curve.pieces) : curve
    }

    // MARK: - The kinds of break

    /// What happens around a sample without a value.
    private func missing(_ last: Sample, _ missing: Sample, _ next: Sample?) -> Gap {
        guard let next, next.isReal else { return Gap(before: border(last, missing).place) }
        return hole(at: missing.at) ?? broken(border(last, missing), border(next, missing))
    }

    /// The last real sample on the way from a real one to one that is not.
    private func border(_ real: Sample, _ missing: Sample) -> Sample {
        // Off the paper it does not matter where it ends.
        guard real.place.y >= box.minY, real.place.y <= box.maxY else { return real }
        var (inside, outside) = (real, missing.at)
        for _ in 0 ..< Break.halvings {
            let middle = (inside.at + outside) / 2
            guard middle != inside.at, middle != outside else { break }
            let sample = sample(middle)
            if sample.isReal { inside = sample } else { outside = middle }
        }
        return inside
    }

    /// The two sides of a jump between two samples. Nil when the curve is only steep there.
    private func jump(_ from: Sample, _ to: Sample) -> Gap? {
        var (from, to) = (from, to)
        for _ in 0 ..< Break.halvings {
            let middle = sample((from.at + to.at) / 2)
            guard middle.at != from.at, middle.at != to.at else { break }
            guard middle.isReal else { return broken(border(from, middle), border(to, middle)) }
            if from.place.distance(to: middle.place) >= middle.place.distance(to: to.place) { to = middle } else { from = middle }
            if from.place.distance(to: to.place) < Break.calm { return nil }
        }
        return broken(from, to)
    }

    /// A single point without a value where both sides meet. Both have to come to rest there: the cosine of 1/x is the same on both sides, and still
    /// gets close to no height at all.
    private func hole(at: Double) -> Gap? {
        guard let unit, isCalm(at: at, -unit), isCalm(at: at, unit) else { return nil }
        let goals = [1.0, 2, 4].compactMap { goal(at: at, unit / $0) }
        guard goals.count == 3, let first = goals.first, goals.allSatisfy({ $0.ring.distance(to: first.ring) < 1 }) else { return nil }
        return Gap(before: first.sides.0, after: first.sides.1, rings: [first.ring])
    }

    /// Where both sides are heading, as seen from this close. Nil when they head for different places.
    private func goal(at: Double, _ unit: Double) -> (ring: CGPoint, sides: (CGPoint, CGPoint))? {
        let sides = places([-Break.further, -Break.near, Break.near, Break.further].map { at + $0 * unit })
        guard sides.allSatisfy(box.contains) else { return nil }
        let part = CGFloat(Break.near / (Break.further - Break.near))
        func goal(_ from: CGPoint, _ to: CGPoint) -> CGPoint { CGPoint(x: to.x + (to.x - from.x) * part, y: to.y + (to.y - from.y) * part) }
        let (left, right) = (goal(sides[0], sides[1]), goal(sides[3], sides[2]))
        guard left.distance(to: right) < 1 else { return nil }
        return (CGPoint(x: (left.x + right.x) / 2, y: (left.y + right.y) / 2), (sides[1], sides[2]))
    }

    /// Whether the curve comes to rest there from one side, whatever its value is at the very end. The sine of 1/x never does, and has no end
    /// that a ring could mark.
    private func isCalm(at: Double, _ way: Double) -> Bool {
        let places = places([0.05, 0.12, 0.23, 0.4].map { at + $0 * way })
        return places.allSatisfy(box.contains) && zip(places, places.dropFirst()).allSatisfy { $0.distance(to: $1) < Break.calm }
    }

    /// Says which end belongs to the curve, if the jump is at a number that can be asked for exactly.
    private func broken(_ from: Sample, _ to: Sample) -> Gap {
        let bare = Gap(before: from.place, after: to.place)
        guard let unit, box.contains(from.place), box.contains(to.place) else { return bare }
        let middle = (from.at + to.at) / 2, simple = (middle * 1e4).rounded() / 1e4
        guard abs(middle - simple) < unit * 1e-6 else { return bare }
        guard isCalm(at: from.at, -unit), isCalm(at: to.at, unit) else { return bare }
        let real = sample(simple), ends = [from.place, to.place]
        guard real.isReal else { return Gap(before: from.place, after: to.place, rings: ends) }
        let (stops, rings) = (ends.filter { $0.distance(to: real.place) < 1 }, ends.filter { $0.distance(to: real.place) >= 1 })
        let isBetween = stops.isEmpty && box.contains(real.place)
        return Gap(before: from.place, after: to.place, rings: rings, stops: isBetween ? [real.place] : stops)
    }
}
