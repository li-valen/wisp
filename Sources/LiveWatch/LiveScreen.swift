import CoreGraphics
import LiveWatchCore
import os

/// The screen as it is now, for as long as someone holds the feed and not a moment longer.
///
/// `FrameStore` knows the frames, `StreamRun` keeps the streams going, and this brings the two together: the store says which
/// run is wanted, and `follow` sees to it that this is the one there is.
public final class LiveScreen: LiveFeed {
    private let screens: any ScreenFinding
    private let clock: any WatchClock
    private let store = FrameStore()
    private let current = OSAllocatedUnfairLock<StreamRun?>(initialState: nil)

    /// `pictureSize` says how large the picture of a display with that many pixels is to be.
    public convenience init(
        pictureSize: @escaping @Sendable (_ width: Int, _ height: Int) -> (width: Int, height: Int),
        clock: any WatchClock = SystemWatchClock()
    ) {
        self.init(screens: MacScreens(pictureSize: pictureSize), clock: clock)
    }

    init(screens: any ScreenFinding, clock: any WatchClock) {
        self.screens = screens
        self.clock = clock
    }

    deinit {
        guard let run = current.withLock({ $0 }) else { return }
        Task { await run.end() }
    }

    // MARK: - Holding

    public func hold() async throws -> FeedHold {
        try Task.checkCancellation()
        guard screens.isAllowed else { throw LiveFeedError.notAllowed }
        let hold = store.take(at: clock.now).hold
        followWithoutWaiting()
        do {
            try await store.started(clock: clock)
            try Task.checkCancellation()
            return hold
        } catch {
            store.drop(hold)
            followWithoutWaiting()
            throw error
        }
    }

    public func release(_ hold: FeedHold) async {
        store.drop(hold)
        await follow()?.end()
    }

    /// Makes the run that the store wants the current one. Returns the one that is over, for the caller to end. Two calls at
    /// the same time do no harm: the last one sees what is wanted in the end.
    private func follow() -> StreamRun? {
        current.withLock { current in
            let wanted = store.run
            guard current?.number != wanted else { return nil }
            let old = current
            current = wanted.map { StreamRun(number: $0, screens: screens, store: store, clock: clock) }
            if let new = current { Task { await new.begin() } }
            return old
        }
    }

    /// `hold` has its own time limit, and macOS may take longer to stop a stream.
    private func followWithoutWaiting() {
        guard let old = follow() else { return }
        Task { await old.end() }
    }

    public func allDisplays() throws -> [LiveDisplay] { try store.allDisplays() }

    // MARK: - LiveFrames

    public var displays: [LiveDisplay] { store.displays }

    public func newest(of display: CGDirectDisplayID) -> LiveFrame? { store.newest(of: display) }

    public func arrivals(of display: CGDirectDisplayID) -> AsyncStream<LiveFrame> { store.arrivals(of: display) }

    public func frame(
        of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant
    ) async throws -> LiveFrame {
        try Task.checkCancellation()
        if let frame = try store.frame(of: display, seenAfter: moment) { return frame }
        return try await store.nextFrame(of: display, seenAfter: moment) { [self] in
            // Once is enough, unless the display changed while its picture was taken. It ends by being cancelled.
            while true {
                try await clock.sleep(until: max(clock.now, moment) + WatchTiming.frameWait)
                try await current.withLock { $0 }?.takePicture(of: display)
            }
        }
    }
}
