import CoreGraphics

/// Notices loops and scrubs in the way of the pointer while it is still moving. Plain logic without a clock of its own.
///
/// A mark is one stroke of the hand: brisk, without a rest, and back where it began. Moving from one thing to the next, resting
/// and wandering about are none of these. When in doubt nothing was marked, because a mark changes what a question means.
public struct PointerMarkFinder: Sendable {
    /// A pointer that takes this many seconds for one step rests, and the stroke is over.
    private static let rest = 0.25
    /// A loop that has closed is complete when the pointer hardly moves for this long. Otherwise it may still close better.
    private static let settling = 0.1

    private var last: PointerSample?
    private var loop = LoopFinder()
    private var scrub = ScrubFinder()

    public init() {}

    /// All marks in a whole path, as they count for one question.
    public static func marks(in path: PointerPath) -> [PointerMark] { marks(in: path.samples) }

    static func marks(in samples: [PointerSample]) -> [PointerMark] {
        var finder = PointerMarkFinder()
        let found = samples.compactMap { finder.feed($0) }
        return (found + [finder.finish()].compactMap { $0 }).reduce([]) { $0.adding($1) }
    }

    /// Takes the next place of the pointer, moved or not, and returns the mark that is complete with it.
    public mutating func feed(_ sample: PointerSample) -> PointerMark? {
        guard let last else { return begin(at: sample, after: nil) }
        let isStill = last.place.gap(to: sample.place) < PointerPath.smallestStep
        let wait = sample.time - last.time
        if wait >= Self.rest { return begin(at: isStill ? last : sample, after: loop.closed) }
        guard !isStill else {
            guard wait > Self.settling, let mark = loop.closed, !Self.canBecomeLine(mark, at: sample.place) else { return nil }
            return begin(at: sample, after: mark)
        }
        self.last = sample
        if let line = scrub.feed(sample) { return begin(at: sample, after: line) }
        guard let mark = loop.feed(sample), !Self.canBecomeLine(mark, at: sample.place) else { return nil }
        return begin(at: sample, after: mark)
    }

    /// A hand that goes to and fro seldom keeps to one line, and its first two ways can close a flat loop. As long as the pointer
    /// is still there, that loop waits for what comes next.
    private static func canBecomeLine(_ loop: PointerMark, at place: CGPoint) -> Bool {
        ScrubFinder.canGoOn(along: loop.frame, to: place)
    }

    /// The loop that had closed when the keys were let go.
    public mutating func finish() -> PointerMark? {
        let mark = loop.closed
        self = PointerMarkFinder()
        return mark
    }

    /// Starts a new stroke, and hands back what the old one was.
    private mutating func begin(at sample: PointerSample, after mark: PointerMark?) -> PointerMark? {
        self = PointerMarkFinder()
        last = sample
        _ = (loop.feed(sample), scrub.feed(sample))
        return mark
    }
}
