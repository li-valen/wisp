/// What an Esc does that Wisp gets. The first one silences it, before anything is closed.
struct SilencingEsc {
    enum Act { case silence, nothing, closeSomething }

    /// Whoever presses it twice, as for stopping a task, means the voice and no board.
    private static let secondPress: Duration = .seconds(1)
    private let silencedAt: ContinuousClock.Instant?

    init(silencedAt: ContinuousClock.Instant? = nil) { self.silencedAt = silencedAt }

    func pressed(isTalking: Bool, at now: ContinuousClock.Instant = .now) -> (next: SilencingEsc, act: Act) {
        if isTalking { return (SilencingEsc(silencedAt: now), .silence) }
        let isSecond = silencedAt.map { $0.duration(to: now) < Self.secondPress } ?? false
        return (SilencingEsc(), isSecond ? .nothing : .closeSomething)
    }
}
