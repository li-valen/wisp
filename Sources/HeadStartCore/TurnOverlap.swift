/// Looks at the screen for the next turn of a task while the last one is still winding down.
///
/// Between two turns there are three waits: for Claude to end the reply, for the screen to settle after the last step, and for
/// the new picture and element list. One after the other they add up. Here the look begins once the last step has landed. It
/// counts if the app in front reports what changes, and has reported nothing since the look began. If not, there is a new look
/// once the screen is quiet and the reply has ended, which is when it would have been taken anyway. So the next look is never
/// there later than without this, and nothing is sent any earlier.
@MainActor
public final class TurnOverlap<Look: Sendable> {
    /// One try at being early.
    @MainActor
    private final class Attempt {
        /// Of the look that counts, if it looked twice.
        var begunAt: Moment
        /// Whether the screen has settled since the last step.
        var isSettled = false
        /// Whether the look began after that.
        var isAfterSettling = false
        var task: Task<Look, Error>?

        init(begunAt: Moment) { self.begunAt = begunAt }
    }

    /// So long after a step Claude may be in the middle of writing the next one. A look would only be in its way.
    private static var nextStep: Duration { .milliseconds(100) }

    private let isOn: Bool
    private let clock: any HeadStartClock
    private let settle: @MainActor @Sendable () async throws -> Void
    private let lastChange: @MainActor @Sendable () async -> Moment?
    private let look: @MainActor @Sendable () async throws -> Look
    private let adopt: @MainActor @Sendable (Look) async -> Void
    private let openConnection: @MainActor () -> Void
    /// Waits for `nextStep` before the attempt.
    private var waiting: Task<Void, Never>?
    private var attempt: Attempt?
    /// When the last step of this turn began. Nil if there was none.
    private var stepBeganAt: Moment?
    private var replyEndedAt: Moment?

    /// - Parameters:
    ///   - isOn: The setting "Head start". Off means settling and looking one after the other, once the reply has ended.
    ///   - settle: Returns when the screen is quiet after the last step, or after the longest time to wait for that.
    ///   - lastChange: When the front app last reported a change, or nil if it has not. Return `clock.now` if the app reports
    ///     nothing at all, so that no look is trusted.
    ///   - look: Takes the picture and reads the list, side by side. This must not change what element numbers mean.
    ///   - adopt: The next reply is about this look, so from now on element numbers mean the ones in it.
    ///   - openConnection: Opens the connection again. Only called when it has not been used for a while.
    public init(
        isOn: Bool, clock: any HeadStartClock, settle: @escaping @MainActor @Sendable () async throws -> Void,
        lastChange: @escaping @MainActor @Sendable () async -> Moment?,
        look: @escaping @MainActor @Sendable () async throws -> Look,
        adopt: @escaping @MainActor @Sendable (Look) async -> Void,
        openConnection: @escaping @MainActor () -> Void
    ) {
        self.isOn = isOn
        self.clock = clock
        self.settle = settle
        self.lastChange = lastChange
        self.look = look
        self.adopt = adopt
        self.openConnection = openConnection
    }

    /// Call it before each step: the screen is about to change.
    public func stepBegins() {
        stop()
        stepBeganAt = clock.now
    }

    /// Call it when a step was carried out and has settled. `isLast`: no other step of this reply is waiting.
    public func stepLanded(isLast: Bool) {
        stop()
        if let replyEndedAt, clock.now - replyEndedAt > HeadStartSettings.connectionLife { openConnection() }
        guard isOn, isLast else { return }
        guard replyEndedAt == nil else { return begin() }
        waiting = Task { [weak self, clock] in
            // Cancelled means that the next step or the end of the turn came first.
            do { try await clock.sleep(until: clock.now + Self.nextStep) } catch { return }
            guard !Task.isCancelled else { return }
            self?.begin()
        }
    }

    /// Call it when the reply of this turn is complete.
    public func replyEnded() { replyEndedAt = clock.now }

    /// The look for the next turn. Call it when the reply has ended and its last step has landed.
    public func nextLook() async throws -> Look {
        defer {
            stop()
            (stepBeganAt, replyEndedAt) = (nil, nil)
        }
        let early = try await earlyLook()
        let look = if let early { early } else { try await settledLook() }
        try Task.checkCancellation()
        await adopt(look)
        try Task.checkCancellation()
        return look
    }

    /// Ends a look that is under way. Call it when the task ends.
    public func stop() {
        waiting?.cancel()
        attempt?.task?.cancel()
        (waiting, attempt) = (nil, nil)
    }

    // MARK: - Looking

    private func begin() {
        let next = Attempt(begunAt: clock.now)
        attempt = next
        next.task = Task { try await run(next) }
    }

    /// Looks while the screen settles, and once more if that was too early to show everything.
    private func run(_ attempt: Attempt) async throws -> Look {
        try Task.checkCancellation()
        attempt.begunAt = clock.now
        let early = Task { try await look() }
        do {
            try await settle()
            try Task.checkCancellation()
            let isGood = await showsEverything(since: attempt.begunAt)
            attempt.isSettled = true
            if isGood { return try await value(of: early) }
        } catch {
            early.cancel()
            throw error
        }
        early.cancel()
        (attempt.begunAt, attempt.isAfterSettling) = (clock.now, true)
        return try await look()
    }

    /// Nil if there is none that can be used. If it failed, the next one is tried in its place, and that one throws.
    private func earlyLook() async throws -> Look? {
        guard isOn, stepBeganAt != nil else { return nil }
        if attempt == nil { begin() }
        guard let attempt, let task = attempt.task, await isUsable(attempt) else {
            stop()
            return nil
        }
        do { return try await value(of: task) } catch {
            try Task.checkCancellation()
            return nil
        }
    }

    /// Whether it shows the screen at least as it is now that the reply has ended. As long as the screen has not settled, the
    /// attempt finds that out itself. What changes from here on would have been missed without looking ahead as well.
    private func isUsable(_ attempt: Attempt) async -> Bool {
        guard attempt.isSettled else { return true }
        if attempt.isAfterSettling, let replyEndedAt, attempt.begunAt >= replyEndedAt { return true }
        guard clock.now - attempt.begunAt <= HeadStartSettings.lookLife else { return false }
        return await showsEverything(since: attempt.begunAt)
    }

    /// Only an app that has reported something since the last step is known to report what happens. Many do not say what
    /// changes inside a page, a canvas or a game.
    private func showsEverything(since begunAt: Moment) async -> Bool {
        guard let stepBeganAt, let change = await lastChange() else { return false }
        return change >= stepBeganAt && change < begunAt
    }

    private func settledLook() async throws -> Look {
        try await settle()
        try Task.checkCancellation()
        return try await look()
    }

    private func value(of task: Task<Look, Error>) async throws -> Look {
        let look = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        try Task.checkCancellation()
        return look
    }
}
