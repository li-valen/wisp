import CoreGraphics

/// Finds a pointer that goes to and fro along one line of text.
struct ScrubFinder: Sendable {
    private enum Limits {
        static let width: CGFloat = 60
        /// There and back, twice.
        static let passes = 4
        /// Each way covers most of the line.
        static let share: CGFloat = 0.6
        /// Going back this far is a turn. Less is a tremble.
        static let turn: CGFloat = 14
        /// A scrub that is higher than this, or than a part of its width, goes over several lines.
        static let height: CGFloat = 22, slope: CGFloat = 0.28
        static let secondsPerPass = 1.0
    }

    /// One way along the line, up to where the pointer turned around.
    private struct Pass {
        let isRightward: Bool
        let box: CGRect
        let begin: Double

        var start: CGFloat { isRightward ? box.minX : box.maxX }
        var end: CGFloat { isRightward ? box.maxX : box.minX }

        func reaching(_ place: CGPoint) -> Pass {
            Pass(isRightward: isRightward, box: box.union(CGRect(origin: place, size: .zero)), begin: begin)
        }
    }

    private var passes: [Pass] = []
    /// Where the pointer was farthest along in the pass it is on.
    private var farthest: PointerSample?

    /// Returns the line as soon as the last way along it is long enough.
    mutating func feed(_ sample: PointerSample) -> PointerMark? {
        advance(to: sample)
        guard passes.count == Limits.passes, let first = passes.first else { return nil }
        let box = passes.dropFirst().reduce(first.box) { $0.union($1.box) }
        guard Self.isFlat(box), passes.allSatisfy({ $0.box.width >= box.width * Limits.share }),
              sample.time - first.begin <= Limits.secondsPerPass * Double(Limits.passes) else { return nil }
        return .scrub(from: box.minX, to: box.maxX, y: box.midY)
    }

    /// Whether a pointer that went back and forth in this box, and is here now, can still be scrubbing along it.
    static func canGoOn(along box: CGRect, to place: CGPoint) -> Bool {
        let all = box.union(CGRect(origin: place, size: .zero))
        return isFlat(all) && box.width >= all.width * Limits.share
    }

    private static func isFlat(_ box: CGRect) -> Bool {
        box.width >= Limits.width && box.height <= min(Limits.height, box.width * Limits.slope)
    }

    private mutating func advance(to sample: PointerSample) {
        guard let last = passes.last, let peak = farthest else {
            farthest = farthest ?? sample
            guard let start = farthest, abs(sample.place.x - start.place.x) >= Limits.turn else { return }
            return turn(at: start, to: sample)
        }
        let ahead = (sample.place.x - peak.place.x) * (last.isRightward ? 1 : -1)
        if ahead >= 0 { farthest = sample }
        if ahead <= -Limits.turn { return turn(at: peak, to: sample) }
        passes[passes.count - 1] = last.reaching(sample.place)
    }

    private mutating func turn(at start: PointerSample, to sample: PointerSample) {
        let pass = Pass(
            isRightward: sample.place.x > start.place.x, box: CGRect(origin: start.place, size: .zero).union(CGRect(origin: sample.place, size: .zero)),
            begin: start.time
        )
        passes = (passes + [pass]).suffix(Limits.passes)
        farthest = sample
    }
}
