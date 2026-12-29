/// Counts quick taps of the shortcut in a row: two open the panel, and three begin hands-free.
///
/// How long people take is all in here: how long a tap may last, how long the pause behind it, and how long the panel waits for a third one. The panel waited for
/// less than the longest pause once, and then it came up in front of whoever tapped three times at an ordinary pace.
public struct TapsInARow: Equatable, Sendable {
    /// The longest time between letting go of one tap and starting the next. macOS gives a double click half a second from one press to the next, and two keys at once
    /// are slower than a finger on a mouse.
    public static let longestGap: Duration = .milliseconds(500)
    /// The longest that a tap lasts. A quick one is down for a tenth of a second. Whoever says something meanwhile talks longer than this.
    public static let longestTap: Duration = .milliseconds(600)
    /// What the timer of a busy Mac and the way from the keyboard may take.
    private static let spare: Duration = .milliseconds(50)
    private static let most = 3

    private let count: Int
    private let previousEnd: ContinuousClock.Instant?
    /// The taps before have done something already, so one that belongs to them does nothing more.
    private let isSpent: Bool

    public init() { self.init(count: 0, previousEnd: nil, isSpent: false) }

    private init(count: Int, previousEnd: ContinuousClock.Instant?, isSpent: Bool) { (self.count, self.previousEnd, self.isSpent) = (count, previousEnd, isSpent) }

    /// How long the panel waits behind the second tap. After that no third one can come any more.
    /// - Parameter lag: How long after a key went down that is known at the latest.
    public static func wait(lag: Duration) -> Duration { longestGap + lag + spare }

    /// Whether something that begins then still belongs to the last tap.
    public func isFollowed(by start: ContinuousClock.Instant) -> Bool { previousEnd.map { $0 <= start && $0.duration(to: start) <= Self.longestGap } ?? false }

    /// Returns what to keep for the next tap, and how many there are with this one. 0 for one that only belongs to taps that have done something already, as a
    /// fourth one does.
    /// - Parameter isAwaited: The panel still waits for this one, so it belongs to the others whatever the clocks say.
    public func tapped(from start: ContinuousClock.Instant, to end: ContinuousClock.Instant, isAwaited: Bool = false) -> (state: TapsInARow, count: Int) {
        let isNext = isAwaited || isFollowed(by: start)
        if isNext, isSpent { return (TapsInARow(count: 0, previousEnd: end, isSpent: true), 0) }
        let count = isNext ? count + 1 : 1
        return (TapsInARow(count: count, previousEnd: end, isSpent: count == Self.most), count)
    }

    /// The last tap has done something by itself.
    public var spent: TapsInARow { TapsInARow(count: count, previousEnd: previousEnd, isSpent: true) }
}
