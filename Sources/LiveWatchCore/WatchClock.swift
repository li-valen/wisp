/// The time, so that tests can run on a clock of their own. Everything in this package gets one; nothing calls `.now`,
/// `Task.sleep` or `Date` itself.
public protocol WatchClock: Sendable {
    var now: ContinuousClock.Instant { get }
    /// Returns at that moment, at once if it has passed. Throws `CancellationError`, also when cancelled beforehand.
    func sleep(until moment: ContinuousClock.Instant) async throws
}

public struct SystemWatchClock: WatchClock {
    public init() {}

    public var now: ContinuousClock.Instant { .now }

    public func sleep(until moment: ContinuousClock.Instant) async throws {
        try await Task.sleep(until: moment, tolerance: .milliseconds(1), clock: .continuous)
    }
}

/// Times that more than one part goes by. How long settling may take is in HANDS.md's `HandsTiming`, and nowhere else.
public enum WatchTiming {
    /// How long the first frames may take after `hold`.
    public static let start: Duration = .seconds(1)
    /// The stream sends at most one picture in this time.
    public static let frameInterval: Duration = .milliseconds(33)
    /// Two pictures in a row. Nothing new for a shorter time says nothing.
    public static let still: Duration = .milliseconds(67)
    /// A frame that was true this short a time ago shows the present.
    public static let present: Duration = .milliseconds(100)
    /// How long to wait for the stream before taking a single picture. A stream that is alive answers within one interval.
    public static let frameWait: Duration = .milliseconds(50)
    /// How long a click may go without any sign of life before the next step.
    public static let firstSign: Duration = .milliseconds(150)
    /// How long pictures alone may hold up the next step of a reply once the events are quiet.
    public static let longestMotion: Duration = .milliseconds(600)
    /// An area that changed in each of the last `restlessStretches` stretches of this length moves by itself.
    public static let restlessStretch: Duration = .seconds(1)
    public static let restlessStretches = 3
    /// How long changes are remembered.
    public static let memory: Duration = .seconds(10)
    /// A `ReadyCheck` is of no use after this. Claude's first words usually take about a second.
    public static let checkAge: Duration = .seconds(3)
}

public enum WatchLimits {
    /// Of one change or comparison. More are joined to larger ones.
    public static let areas = 16
}
