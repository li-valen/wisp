/// When the screen counts as having reacted to a step. Plain logic over times.
public struct QuietRule: Equatable, Sendable {
    public enum Answer: Equatable, Sendable {
        case settled
        /// Look again after this time. Earlier is no use.
        case wait(Duration)
    }

    /// How often to look for the window of an app that is starting.
    private static let windowPause: Duration = .milliseconds(40)

    /// How long nothing may happen.
    public let quiet: Duration
    /// When to go on regardless, counted from the step.
    public let limit: Duration
    /// Whether there has to be a window, as after opening an app.
    public let needsWindow: Bool

    /// `canHear`: whether the app sends events. Without them quiet means nothing, so the rule waits longer.
    public init(_ moment: SettleMoment, canHear: Bool = true) {
        let times = HandsTiming.settle(moment)
        quiet = canHear ? times.quiet : min(times.quiet * 3, times.limit)
        limit = times.limit
        switch moment {
        case .after(.open), .after(.focus): needsWindow = true
        default: needsWindow = false
        }
    }

    /// `hasWindow` is only asked once it is quiet, as it costs a call to the app.
    public func answer(
        step: ContinuousClock.Instant, lastEvent: ContinuousClock.Instant?, now: ContinuousClock.Instant,
        hasWindow: () -> Bool = { true }
    ) -> Answer {
        let end = step + limit
        guard now < end else { return .settled }
        let quietAt = max(step, lastEvent ?? step) + quiet
        guard now >= quietAt else { return .wait(min(quietAt, end) - now) }
        guard needsWindow, !hasWindow() else { return .settled }
        return .wait(min(Self.windowPause, end - now))
    }
}
