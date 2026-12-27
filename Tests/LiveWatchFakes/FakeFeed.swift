import CoreGraphics
import Foundation
import LiveWatchCore

/// A feed that shows what the test puts in. It follows `LiveFrames` except in two things: it never waits, so a frame that is
/// not there yet is an error, and a slow reader misses nothing.
public final class FakeFeed: LiveFeed, @unchecked Sendable {
    private struct Reader {
        let id: Int
        let display: CGDirectDisplayID
        let continuation: AsyncStream<LiveFrame>.Continuation
    }

    /// Guards everything below.
    private let lock = NSLock()
    private var watched: [LiveDisplay]
    private var frames: [CGDirectDisplayID: LiveFrame] = [:]
    private var readers: [Reader] = []
    private var holds: Set<FeedHold> = []
    private var lastNumber = 0
    private var failure: LiveFeedError?

    public init(displays: [LiveDisplay] = [.madeUp()]) {
        watched = displays
    }

    // MARK: - For the test

    /// Shows a new picture on its display.
    @discardableResult
    public func show(
        _ gray: GrayImage, on display: LiveDisplay = .madeUp(), at capturedAt: ContinuousClock.Instant
    ) -> LiveFrame {
        lock.withLock {
            lastNumber += 1
            let frame = LiveFrame.madeUp(gray, on: display, serial: lastNumber, at: capturedAt)
            frames[display.id] = frame
            readers.filter { $0.display == display.id }.forEach { $0.continuation.yield(frame) }
            return frame
        }
    }

    /// The displays still look the same at that moment.
    public func stayStill(until moment: ContinuousClock.Instant) {
        lock.withLock { frames = frames.mapValues { $0.seen(at: moment) } }
    }

    /// From now on `frame` and `hold` throw this.
    public func fail(_ error: LiveFeedError?) {
        lock.withLock { failure = error }
    }

    public func unplug(_ display: CGDirectDisplayID) {
        lock.withLock {
            watched.removeAll { $0.id == display }
            frames[display] = nil
            readers.filter { $0.display == display }.forEach { $0.continuation.finish() }
            readers.removeAll { $0.display == display }
        }
    }

    /// The displays there are now, also ones that lie elsewhere or have another size. Their old frames are gone.
    public func connect(_ displays: [LiveDisplay]) {
        lock.withLock {
            frames = frames.filter { _, frame in displays.contains(frame.display) }
            watched = displays
        }
    }

    /// Of the newest picture.
    public var lastSerial: Int? { lock.withLock { frames.values.map(\.serial).max() } }

    public var holdCount: Int { lock.withLock { holds.count } }

    // MARK: - LiveFeed

    public var displays: [LiveDisplay] { lock.withLock { watched } }

    public func newest(of display: CGDirectDisplayID) -> LiveFrame? { lock.withLock { frames[display] } }

    public func frame(
        of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant
    ) async throws -> LiveFrame {
        try Task.checkCancellation()
        return try lock.withLock {
            if let failure { throw failure }
            guard watched.contains(where: { $0.id == display }) else { throw LiveFeedError.noSuchDisplay }
            guard let frame = frames[display], frame.seenAt >= moment else {
                throw LiveFeedError.failed("the test has not shown a frame this new")
            }
            return frame
        }
    }

    public func arrivals(of display: CGDirectDisplayID) -> AsyncStream<LiveFrame> {
        let (stream, continuation) = AsyncStream.makeStream(of: LiveFrame.self)
        lock.withLock {
            guard watched.contains(where: { $0.id == display }) else { return continuation.finish() }
            lastNumber += 1
            readers.append(Reader(id: lastNumber, display: display, continuation: continuation))
            if let frame = frames[display] { continuation.yield(frame) }
        }
        return stream
    }

    public func hold() async throws -> FeedHold {
        try lock.withLock {
            if let failure { throw failure }
            lastNumber += 1
            let hold = FeedHold(number: lastNumber)
            holds.insert(hold)
            return hold
        }
    }

    /// After the last hold the readers' streams end, as they do for real.
    public func release(_ hold: FeedHold) async {
        lock.withLock {
            guard holds.remove(hold) != nil, holds.isEmpty else { return }
            readers.forEach { $0.continuation.finish() }
            readers = []
            frames = [:]
            watched = []
        }
    }
}
