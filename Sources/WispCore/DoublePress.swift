/// Recognizes two quick taps of Control+Option in a row, which open the panel.
///
/// Only taps that are too short for a question are reported here, so a double press never asks anything.
public struct DoublePress: Equatable, Sendable {
    /// The longest time between letting go of the first tap and starting the second.
    public static let longestGap: Duration = .milliseconds(400)

    private let previousEnd: ContinuousClock.Instant?

    public init() {
        self.init(previousEnd: nil)
    }

    private init(previousEnd: ContinuousClock.Instant?) {
        self.previousEnd = previousEnd
    }

    /// Returns what to keep for the next tap, and whether this one completes a pair. A third tap starts a new pair.
    public func tapped(
        from start: ContinuousClock.Instant, to end: ContinuousClock.Instant
    ) -> (state: DoublePress, isDouble: Bool) {
        let isDouble = previousEnd.map { $0 <= start && $0.duration(to: start) <= Self.longestGap } ?? false
        return (DoublePress(previousEnd: isDouble ? nil : end), isDouble)
    }
}
