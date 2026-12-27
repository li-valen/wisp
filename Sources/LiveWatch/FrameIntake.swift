import CoreVideo
import LiveWatchCore

/// Turns what macOS sends of one display into frames in the store. Each stream has its own.
///
/// A picture is compared with the newest frame first, which takes less time than copying it. So a screen that was drawn again
/// without looking different, for example because one of Wisp's windows moved, is not news to anyone.
final class FrameIntake: @unchecked Sendable {  // a stream's events come one after the other
    private let store: FrameStore
    private let display: LiveDisplay
    private let run: Int
    private let clock: any WatchClock
    /// Until it has sent a picture, a stream cannot know whether the store's frame is still true.
    private var hasPicture = false

    init(store: FrameStore, display: LiveDisplay, run: Int, clock: any WatchClock) {
        self.store = store
        self.display = display
        self.run = run
        self.clock = clock
    }

    /// Throws `LiveFeedError` when the stream is of no use any more.
    func take(_ event: StreamEvent) throws {
        switch event {
        case let .picture(buffer, shownAt, row):
            try add(buffer, at: shownAt ?? clock.now, lookingFirstAt: row)
            hasPicture = true
        case let .still(moment):
            guard hasPicture else { return }
            store.seen(display, at: moment ?? clock.now, run: run)
        case let .stopped(error):
            throw error
        }
    }

    func add(_ buffer: CVPixelBuffer, at moment: ContinuousClock.Instant, lookingFirstAt row: Int = 0) throws {
        if let newest = store.newest(of: display.id), let old = newest.picture as? BufferPicture,
           old.shows(buffer, lookingFirstAt: row) {
            return store.seen(display, at: moment, serial: newest.serial, run: run)
        }
        let picture = try BufferPicture.converting(buffer)
        let (came, wanted) = (picture.gray.bounds, display.bounds)
        guard came == wanted else {
            throw LiveFeedError.failed(
                "a picture of \(came.width) x \(came.height) pixels came instead of \(wanted.width) x \(wanted.height)"
            )
        }
        store.add(picture, gray: picture.gray, of: display, at: moment, run: run)
    }
}
