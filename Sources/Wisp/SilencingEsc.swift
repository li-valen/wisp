/// What an Esc does that Wisp gets. While there is something to silence it does only that, and nothing is closed.
struct SilencingEsc {
    /// Whoever presses it twice, as for stopping a task, means the voice and no board. Two presses that are meant take longer.
    private static let doublePress: Duration = .milliseconds(350)
    private let silencedAt: ContinuousClock.Instant?

    init(silencedAt: ContinuousClock.Instant? = nil) { self.silencedAt = silencedAt }

    /// - Parameter hasSilenced: Whether this press has just silenced Wisp.
    /// - Returns: Whether it closes a board or wipes the marks.
    func pressed(hasSilenced: Bool, at now: ContinuousClock.Instant = .now) -> (next: SilencingEsc, closes: Bool) {
        if hasSilenced { return (SilencingEsc(silencedAt: now), false) }
        let isSecond = silencedAt.map { $0.duration(to: now) < Self.doublePress } ?? false
        return (SilencingEsc(), !isSecond)
    }
}
