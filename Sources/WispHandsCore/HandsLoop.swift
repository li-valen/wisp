/// Answers one request at a time: asks Claude, carries out the "@do" lines while the reply is still being written, looks
/// again, and goes on until the task is over. Questions with nothing to do go through it as well.
@MainActor
public final class HandsLoop {
    private let parts: HandsParts
    private let settings: HandsSettings
    private let limits: HandsLimits
    private var current: HandsTask?

    public init(
        brain: any HandsBrain, pictures: any PictureTaking, listing: any ElementListing, hands: any HandsActing,
        settling: any ScreenSettling, watcher: any StopWatching, stage: any HandsStage, poster: any EventPosting,
        settings: HandsSettings, limits: HandsLimits = .standard
    ) {
        parts = HandsParts(
            brain: brain, pictures: pictures, listing: listing, hands: hands, settling: settling, watcher: watcher,
            stage: stage, poster: poster
        )
        self.settings = settings
        self.limits = limits
    }

    /// `pictures` are of every screen, taken when the user finished asking. A task that is still running is stopped first.
    /// Throws what went wrong with the connection, the pictures or the permissions, and `CancellationError` if the caller
    /// was cancelled. Everything is let go of and switched off by the time it returns.
    public func run(_ request: String, pictures: [HandsPicture]) async throws -> HandsOutcome {
        let earlier = current
        earlier?.stop.halt(.app)
        let task = HandsTask(parts: parts, settings: settings, limits: limits)
        current = task
        defer { if current === task { current = nil } }
        let work = task.begin(request, pictures: pictures, after: earlier)
        let stop = task.stop
        let outcome = try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            stop.halt(.app)
        }
        // Being cancelled is not an answer to the question.
        if outcome == .stopped(.app) { try Task.checkCancellation() }
        return outcome
    }

    /// Once this returns, nothing is held down and nothing more is posted. Without a task it does nothing.
    public func stop(_ reason: StopReason) {
        current?.stop.halt(reason)
    }
}

/// Everything a task works with.
struct HandsParts {
    let brain: any HandsBrain
    let pictures: any PictureTaking
    let listing: any ElementListing
    let hands: any HandsActing
    let settling: any ScreenSettling
    let watcher: any StopWatching
    let stage: any HandsStage
    let poster: any EventPosting
}
