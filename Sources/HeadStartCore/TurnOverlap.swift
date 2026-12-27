/// Looks at the screen for the next turn of a task while the last one is still winding down.
///
/// Between two turns there are three waits: for Claude to end the reply, for the screen to settle after the last step, and for
/// the new picture and element list. One after the other they add up. Here the look begins as soon as a step has landed, and it
/// counts if nothing on the screen has changed since. If something has, it looks again once the screen is quiet, which is when
/// it would have looked anyway. So it is never later than without this, and nothing is sent any earlier.
@MainActor
public final class TurnOverlap<Look: Sendable> {
    private struct Taken: Sendable {
        let look: Look
        let begunAt: Moment
        /// Whether it began after the screen had settled.
        let isSettled: Bool
    }

    /// The front app may not report everything, such as a video, so an older look is taken again.
    private static var lookLife: Duration { .seconds(2) }

    private let isOn: Bool
    private let clock: any HeadStartClock
    private let settle: @MainActor @Sendable () async throws -> Void
    private let lastChange: @MainActor @Sendable () async -> Moment?
    private let look: @MainActor @Sendable () async throws -> Look
    private let openConnection: @MainActor () -> Void
    private var ahead: Task<Taken, Error>?
    private var replyEndedAt: Moment?

    /// - Parameters:
    ///   - isOn: The setting "Head start". Off means settling and looking one after the other, once the reply has ended.
    ///   - settle: Returns when the screen is quiet after the last step, or after the longest time to wait for that.
    ///   - lastChange: When the front app last reported a change, or nil if it has not. Return `clock.now` if the app reports
    ///     nothing at all, so that no look is trusted.
    ///   - look: Takes the picture and reads the list, side by side.
    ///   - openConnection: Opens the connection again. Only called when it has not been used for a while.
    public init(
        isOn: Bool, clock: any HeadStartClock, settle: @escaping @MainActor @Sendable () async throws -> Void,
        lastChange: @escaping @MainActor @Sendable () async -> Moment?,
        look: @escaping @MainActor @Sendable () async throws -> Look,
        openConnection: @escaping @MainActor () -> Void
    ) {
        self.isOn = isOn
        self.clock = clock
        self.settle = settle
        self.lastChange = lastChange
        self.look = look
        self.openConnection = openConnection
    }

    /// Call it before each step, and when the task ends: the screen is about to change.
    public func stepBegins() { stop() }

    /// Call it when a step was carried out and has settled. If it was the last of its turn, the next look is under way already.
    public func stepLanded() {
        stop()
        if let replyEndedAt, clock.now - replyEndedAt > HeadStartSettings.connectionLife { openConnection() }
        guard isOn else { return }
        ahead = Task { try await takeAhead() }
    }

    /// Call it when the reply of this turn is complete.
    public func replyEnded() { replyEndedAt = clock.now }

    /// The look for the next turn. Call it when the reply has ended and its last step has landed.
    public func nextLook() async throws -> Look {
        defer { (ahead, replyEndedAt) = (nil, nil) }
        guard isOn else { return try await takeSettled().look }
        let endedAt = replyEndedAt ?? clock.now
        let early = ahead ?? Task { try await takeAhead() }
        ahead = early
        if let taken = try await value(of: early), await isStillGood(taken, endedAt: endedAt) { return taken.look }
        try Task.checkCancellation()
        return try await takeSettled().look
    }

    /// Ends a look that is under way.
    public func stop() {
        ahead?.cancel()
        ahead = nil
    }

    // MARK: - Looking

    /// Nil if it failed. It is tried again then, and that one throws.
    private func value(of early: Task<Taken, Error>) async throws -> Taken? {
        let result = await withTaskCancellationHandler { await early.result } onCancel: { early.cancel() }
        try Task.checkCancellation()
        return try? result.get()
    }

    private func takeAhead() async throws -> Taken {
        let begunAt = clock.now
        async let settled: Void = settle()
        let taken = Taken(look: try await look(), begunAt: begunAt, isSettled: false)
        try await settled
        guard await hasChanged(since: begunAt) else { return taken }
        return try await takeSettled()
    }

    private func takeSettled() async throws -> Taken {
        try await settle()
        try Task.checkCancellation()
        let begunAt = clock.now
        return Taken(look: try await look(), begunAt: begunAt, isSettled: true)
    }

    private func isStillGood(_ taken: Taken, endedAt: Moment) async -> Bool {
        // Without looking ahead it would have been taken at the same time or earlier.
        if taken.isSettled, taken.begunAt >= endedAt { return true }
        guard clock.now - taken.begunAt <= Self.lookLife else { return false }
        return await !hasChanged(since: taken.begunAt)
    }

    private func hasChanged(since moment: Moment) async -> Bool {
        await lastChange().map { $0 >= moment } ?? false
    }
}
