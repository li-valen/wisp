// Getting along with the person at the Mac, who goes on with their own work.

extension StepRunner {
    /// Between two tries, also if their hands are at rest: a menu may be open, or Wisp's own panel has the keyboard.
    private static let betweenTries: Duration = .milliseconds(200)

    func mayTakeFront(for command: HandCommand) -> Bool {
        command.standsAlone || parts.person.quiet() >= HandsTiming.rest
    }

    /// Returns once they have touched nothing for a second. The task's time stands still meanwhile. If they go on for too long, the step fails, and
    /// Claude tries another way or asks them.
    /// - Parameter begin: When the step was tried first.
    func waitForHands(since begin: ContinuousClock.Instant) async throws {
        clock.pause()
        defer { clock.start() }
        let end = begin + limits.patience
        try await Task.sleep(for: Self.betweenTries)
        while true {
            try checkGate()
            guard now() < end else { throw HandsFailure.onlyInFront }
            let missing = HandsTiming.rest - parts.person.quiet()
            guard missing > .zero else { return }
            try await Task.sleep(for: min(missing, Self.betweenTries))
        }
    }
}
