import WispHandsCore

/// What an Esc does that Wisp gets. While there is something to silence it does only that, and nothing is closed.
struct SilencingEsc {
    /// Whoever presses it twice, as for stopping a task, means the voice and no board. Two presses that are meant take longer.
    private static let doublePress: Duration = .milliseconds(350)
    /// So long after a task or a question was stopped with it, further presses still mean that.
    private static let echo: Duration = .seconds(1)
    private let silencedAt: ContinuousClock.Instant?, pressedAt: ContinuousClock.Instant?, stoppedAt: ContinuousClock.Instant?

    /// - Parameter stoppedAt: When it has stopped a task or a question last.
    init(silencedAt: ContinuousClock.Instant? = nil, pressedAt: ContinuousClock.Instant? = nil, stoppedAt: ContinuousClock.Instant? = nil) {
        (self.silencedAt, self.pressedAt, self.stoppedAt) = (silencedAt, pressedAt, stoppedAt)
    }

    /// - Parameter hasSilenced: Whether this press has just silenced Wisp.
    /// - Returns: Whether it closes a board or wipes the marks.
    func pressed(hasSilenced: Bool, at now: ContinuousClock.Instant = .now) -> (next: SilencingEsc, closes: Bool) {
        if hasSilenced { return (SilencingEsc(silencedAt: now, pressedAt: now), false) }
        if let stoppedAt, stoppedAt.duration(to: now) < Self.echo { return (self, false) }
        let isSecond = silencedAt.map { $0.duration(to: now) < Self.doublePress } ?? false
        return (SilencingEsc(pressedAt: now), !isSecond)
    }

    /// Whether the next press stops what Wisp is about to do, as it does while a task runs.
    func isSecond(at now: ContinuousClock.Instant = .now) -> Bool { pressedAt.map { $0.duration(to: now) <= .seconds(StopRule.escapeSeconds) } ?? false }
}
