import CoreGraphics
import Foundation
import LiveWatchCore
import LiveWatchFakes
import XCTest

/// Displays that come and go, late pictures, and what is held on to.
final class ChangeWatchFeedTests: ChangeWatchTestCase {
    func testAnOlderPictureThatComesLateIsIgnored() async {
        let feed = BareFeed(displays: [.madeUp()])
        let watch = ChangeWatch(frames: feed, comparing: PictureDiff(), clock: clock)
        feed.put(.madeUp(page, serial: 2, at: clock.at(.milliseconds(33))))
        await clock.advance(by: .milliseconds(40))
        await watch.begin()
        feed.deliver(.madeUp(.plain(), serial: 1, at: clock.start), to: 1)
        await clock.advance(by: .milliseconds(40))
        feed.put(.madeUp(page, serial: 3, at: clock.now))
        let change = await watch.change(on: 1, since: clock.at(.milliseconds(33)))
        XCTAssertNil(change)
    }

    func testItHoldsNobodyUpWhileItIsNotWatching() async throws {
        show(page)
        let end = clock.now + .seconds(10)
        let isQuiet = try await atOnce { [watch, clock] in
            try await watch.quiet(for: .seconds(1), since: clock.now, until: end)
        }
        XCTAssertTrue(isQuiet)
        let sign = try await atOnce { [watch, clock] in try await watch.appearance(since: clock.now, until: end) }
        XCTAssertNil(sign)
    }

    func testTheEndOfTheFeedEndsEveryWait() async throws {
        let hold = try await feed.hold()
        let step = await beginWatching()
        await clock.advance(by: .milliseconds(1))
        show(page.painting(button, shade: 0))
        let quiet = ChangeAnswer(clock) { [watch] in
            try await watch.quiet(for: .seconds(2), since: step, until: step + .seconds(10))
        }
        let sign = ChangeAnswer(clock) { [watch, clock] in
            try await watch.appearance(since: clock.now, until: step + .seconds(10))
        }
        try await clock.waitForSleepers(2)
        await feed.release(hold)
        let isQuiet = try await quiet.value()
        XCTAssertTrue(isQuiet)
        let nothing = try await sign.value()
        XCTAssertNil(nothing)
        XCTAssertEqual(clock.now, step + .milliseconds(1), "nobody waited")
    }

    func testBeginningAgainForgetsNothing() async {
        let step = await beginWatching()
        await clock.advance(by: .milliseconds(10))
        show(page.painting(button, shade: 0))
        await watch.begin()
        let change = await watch.change(on: 1, since: step)
        XCTAssertEqual(change?.areas, [button])
    }

    func testEveryDisplayCounts() async throws {
        let (left, right) = (LiveDisplay.madeUp(), LiveDisplay.madeUp(id: 2, x: 480))
        let feed = FakeFeed(displays: [left, right])
        let watch = ChangeWatch(frames: feed, comparing: PictureDiff(), clock: clock)
        for display in [left, right] { feed.show(page, on: display, at: clock.now) }
        await watch.begin()
        await clock.advance(by: .seconds(1))
        for (first, second) in [(left, right), (right, left)] {
            let step = clock.now
            for (display, shade) in [(first, 0), (second, 255)] as [(LiveDisplay, UInt8)] {
                await clock.advance(by: .milliseconds(50))
                let picture = page.painting(button, shade: shade).painting(area(0, 0, 9, 9), shade: UInt8(first.id))
                feed.show(picture, on: display, at: clock.now)
            }
            let sign = try await atOnce { [watch] in try await watch.appearance(since: step, until: step + .seconds(1)) }
            XCTAssertEqual(sign?.display, first.id, "the first one, on whatever display")
            await clock.advance(by: .milliseconds(20))
            let isQuiet = try await atOnce { [watch, clock] in
                try await watch.quiet(for: .milliseconds(60), since: step, until: clock.now)
            }
            XCTAssertFalse(isQuiet, "quiet on one display is not enough")
            let onFirst = await watch.change(on: first.id, since: step + .milliseconds(50))
            XCTAssertNil(onFirst)
        }
    }

    func testADisplayThatJoinsLaterIsNoticedByAQuestionThatIsWaiting() async throws {
        let feed = BareFeed(displays: [.madeUp()])
        let right = LiveDisplay.madeUp(id: 2, x: 480)
        let watch = ChangeWatch(frames: feed, comparing: PictureDiff(), clock: clock)
        feed.put(.madeUp(page, serial: 1, at: clock.now))
        await watch.begin()
        let step = clock.now
        let place = area(300, 190, 5, 5)
        let answer = ChangeAnswer(clock) {
            try await watch.appearance(in: place, of: 1, since: step, until: step + .seconds(9))
        }
        try await clock.waitForSleepers(1)
        feed.join(right)
        await clock.advance(by: .milliseconds(50))
        // The same pixels again: nobody is told, but it is a chance to look around.
        feed.deliver(.madeUp(page, serial: 2, at: clock.now), to: 1)
        await clock.advance(by: .milliseconds(50))
        XCTAssertEqual(feed.readerCount, 2)
        answer.cancel()
    }

    func testItLetsGoOfFramesAndOfItself() async {
        weak var picture: HeldPicture?
        weak var gone: ChangeWatch?
        let feed = BareFeed(displays: [.madeUp()])
        do {
            let watch = ChangeWatch(frames: feed, comparing: PictureDiff(), clock: clock)
            gone = watch
            do {
                let held = HeldPicture()
                picture = held
                feed.put(LiveFrame(display: .madeUp(), serial: 1, capturedAt: clock.now, gray: page, picture: held))
            }
            await watch.begin()
            let change = await watch.change(on: 1, since: clock.now)
            XCTAssertNil(change, "it is watching")
            XCTAssertNotNil(picture)
            feed.put(nil)
            XCTAssertNil(picture, "the capture stream has only a few buffers")
            XCTAssertEqual(feed.readerCount, 1)
        }
        await clock.advance(by: .zero)
        XCTAssertNil(gone)
        XCTAssertEqual(feed.readerCount, 0)
    }

    /// On the real clock and with everything at once: pictures, questions and cancelled ones. Everybody gets an answer in time.
    func testNoQuestionHangsWhileEverythingHappensAtOnce() async throws {
        let feed = FakeFeed()
        let watch = ChangeWatch(frames: feed, comparing: PictureDiff())
        feed.show(page, at: .now)
        await watch.begin()
        let begin = ContinuousClock.now
        let end = begin + .milliseconds(300)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 0..<200 {
                let question = Task {
                    try await Task.sleep(for: .milliseconds(number))
                    if number.isMultiple(of: 2) {
                        _ = try await watch.quiet(for: .milliseconds(60), since: begin, until: end)
                    } else {
                        _ = try await watch.appearance(since: .now + .milliseconds(number), until: end)
                    }
                }
                if number.isMultiple(of: 5) { question.cancel() }
                group.addTask {
                    do { try await question.value } catch is CancellationError { XCTAssertTrue(number.isMultiple(of: 5)) }
                }
            }
            group.addTask {
                for frame in 0..<40 {
                    feed.show(.speckled(width: 64, height: 64, seed: frame), at: .now)
                    try await Task.sleep(for: .milliseconds(10))
                }
            }
            try await group.waitForAll()
        }
        XCTAssertLessThan(begin.duration(to: .now), .seconds(5))
    }
}

/// A picture of which one can see whether somebody still has it.
private final class HeldPicture: FramePicture {
    func jpeg(of part: PixelRect, pointer: CGPoint?) throws -> Data { Data() }
}

/// Shows exactly what the test says, in whatever order, for what `FakeFeed` rightly refuses.
private final class BareFeed: LiveFrames, @unchecked Sendable {
    private let lock = NSLock()
    private var watched: [LiveDisplay]
    private var frame: LiveFrame?
    private var readers: [CGDirectDisplayID: AsyncStream<LiveFrame>.Continuation] = [:]

    init(displays: [LiveDisplay]) { watched = displays }

    var displays: [LiveDisplay] { lock.withLock { watched } }
    var readerCount: Int { lock.withLock { readers.count } }

    func newest(of display: CGDirectDisplayID) -> LiveFrame? {
        lock.withLock { frame?.display.id == display ? frame : nil }
    }

    func frame(of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant) async throws -> LiveFrame {
        throw LiveFeedError.off
    }

    func arrivals(of display: CGDirectDisplayID) -> AsyncStream<LiveFrame> {
        let (stream, continuation) = AsyncStream.makeStream(of: LiveFrame.self)
        continuation.onTermination = { [weak self] _ in self?.forget(display) }
        lock.withLock { readers[display] = continuation }
        return stream
    }

    func join(_ display: LiveDisplay) { lock.withLock { watched.append(display) } }
    /// Is the newest from now on, but no reader gets it.
    func put(_ frame: LiveFrame?) { lock.withLock { self.frame = frame } }
    func deliver(_ frame: LiveFrame, to display: CGDirectDisplayID) { _ = lock.withLock { readers[display] }?.yield(frame) }

    private func forget(_ display: CGDirectDisplayID) { lock.withLock { readers[display] = nil } }
}
