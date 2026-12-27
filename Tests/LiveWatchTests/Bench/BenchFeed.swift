import CoreGraphics
import Foundation
import LiveWatchCore
import LiveWatchFakes

/// A feed for measuring. Unlike `FakeFeed` it behaves as LiveScreen does when a reader is slow: only the newest is kept.
final class BenchFeed: LiveFrames, @unchecked Sendable {
    private let display: LiveDisplay
    private let lock = NSLock()
    /// Guarded by the lock.
    private var latest: LiveFrame?
    private var readers: [AsyncStream<LiveFrame>.Continuation] = []
    private var serial = 0
    private var isOn = true

    init(size: BenchSize) {
        display = LiveDisplay(
            id: 1, pixelWidth: size.width, pixelHeight: size.height, frame: CGRect(x: 0, y: 0, width: 1512, height: 982)
        )
    }

    var displays: [LiveDisplay] { lock.withLock { isOn ? [display] : [] } }

    func newest(of display: CGDirectDisplayID) -> LiveFrame? { lock.withLock { latest } }

    func frame(of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant) async throws -> LiveFrame {
        guard let frame = newest(of: display), frame.seenAt >= moment else { throw LiveFeedError.failed("nothing that new") }
        return frame
    }

    func arrivals(of display: CGDirectDisplayID) -> AsyncStream<LiveFrame> {
        let (stream, continuation) = AsyncStream.makeStream(of: LiveFrame.self, bufferingPolicy: .bufferingNewest(1))
        lock.withLock {
            guard isOn else { return continuation.finish() }
            readers.append(continuation)
            if let latest { continuation.yield(latest) }
        }
        return stream
    }

    func show(_ gray: GrayImage, at moment: ContinuousClock.Instant, picture: (any FramePicture)? = nil) {
        lock.withLock {
            serial += 1
            let frame = LiveFrame(
                display: display, serial: serial, capturedAt: moment, gray: gray,
                picture: picture ?? MadeUpPicture(serial: serial)
            )
            latest = frame
            readers.forEach { $0.yield(frame) }
        }
    }

    /// macOS says that nothing has changed.
    func stayStill(at moment: ContinuousClock.Instant) {
        lock.withLock { latest = latest?.seen(at: moment) }
    }

    /// As after the last `release`.
    func end() {
        lock.withLock {
            isOn = false
            latest = nil
            readers.forEach { $0.finish() }
            readers = []
        }
    }
}
