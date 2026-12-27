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
    /// The stream sends at most one picture in this time, and none while nothing changes.
    public static let frameInterval: Duration = .milliseconds(33)
    /// Two pictures in a row without a change. A shorter silence says nothing.
    public static let still: Duration = .milliseconds(67)
    /// A frame that was true this short a time ago shows the present.
    public static let present: Duration = .milliseconds(100)
    /// How long to wait for the stream before taking a single picture.
    public static let frameWait: Duration = .milliseconds(100)
    /// How long a click may go without any sign of life before it counts as done.
    public static let firstSign: Duration = .milliseconds(150)
    /// An area that changed this often in this time moves by itself.
    public static let restlessChanges = 3
    public static let restlessSpan: Duration = .milliseconds(1500)
    /// How long changes are remembered.
    public static let memory: Duration = .seconds(10)
    /// A `ReadyCheck` is of no use after this. Claude's first line usually takes about a second.
    public static let checkAge: Duration = .seconds(3)
}

public enum WatchLimits {
    /// Of one change. More are joined to larger ones.
    public static let areas = 16
}
