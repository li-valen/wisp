/// Counts quick taps of the shortcut in a row: two open the panel, and three begin hands-free.
///
/// Only taps that are too short for a question are reported here, so taps in a row never ask anything.
public struct TapsInARow: Equatable, Sendable {
    /// The longest time between letting go of one tap and starting the next.
    public static let longestGap: Duration = .milliseconds(400)
    private static let most = 3

    private let count: Int
    private let previousEnd: ContinuousClock.Instant?
    /// The taps before have done something already, so one that belongs to them does nothing more.
    private let isSpent: Bool

    public init() { self.init(count: 0, previousEnd: nil, isSpent: false) }

    private init(count: Int, previousEnd: ContinuousClock.Instant?, isSpent: Bool) { (self.count, self.previousEnd, self.isSpent) = (count, previousEnd, isSpent) }

    /// Returns what to keep for the next tap, and how many there are with this one. 0 for one that only belongs to taps that have done something already, as a
    /// fourth one does.
    public func tapped(from start: ContinuousClock.Instant, to end: ContinuousClock.Instant) -> (state: TapsInARow, count: Int) {
        let isNext = previousEnd.map { $0 <= start && $0.duration(to: start) <= Self.longestGap } ?? false
        if isNext, isSpent { return (TapsInARow(count: 0, previousEnd: end, isSpent: true), 0) }
        let count = isNext ? count + 1 : 1
        return (TapsInARow(count: count, previousEnd: end, isSpent: count == Self.most), count)
    }

    /// The last tap has done something by itself.
    public var spent: TapsInARow { TapsInARow(count: count, previousEnd: previousEnd, isSpent: true) }
}
