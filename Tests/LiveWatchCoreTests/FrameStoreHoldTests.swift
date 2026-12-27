import LiveWatchCore
import LiveWatchFakes
import XCTest

private final class Buffer: Sendable {}

private struct BufferHolder: FramePicture {
    let buffer: Buffer
    func jpeg(of part: PixelRect, pointer: CGPoint?) throws -> Data { Data() }
}

/// Holds, the start, and what ends the feed.
final class FrameStoreHoldTests: FrameStoreTestCase {
    // MARK: - Holds

    func testWithoutAHoldThereIsNothing() async {
        XCTAssertNil(store.run)
        XCTAssertEqual(store.displays, [])
        await assertThrows(.off) { [store, clock] in _ = try await store.nextFrame(of: 1, seenAfter: clock.start) {} }
        await assertThrows(.off) { [store, clock] in try await store.started(clock: clock) }
    }

    func testTheFeedStaysOnUntilTheLastHoldIsDropped() {
        let old = store.take(at: clock.now)
        store.watch([main], run: old.run)
        show(1, at: 0, run: old.run)
        let new = store.take(at: clock.now)
        XCTAssertNotEqual(old.hold, new.hold)
        XCTAssertEqual(old.run, new.run)
        store.drop(old.hold)
        store.drop(old.hold)
        XCTAssertEqual(store.run, new.run)
        XCTAssertNotNil(store.newest(of: 1))
        store.drop(new.hold)
        XCTAssertNil(store.run)
        XCTAssertNil(store.newest(of: 1), "no frame is kept")
        XCTAssertEqual(store.displays, [])
    }

    /// The stream has only a few buffers, and a picture of the screen has no business in memory once nobody asks.
    func testOnlyTheNewestPictureIsKeptAndNoneAfterTheEnd() {
        let taken = store.take(at: clock.now)
        store.watch([main], run: taken.run)
        weak var first: Buffer?
        weak var second: Buffer?
        autoreleasepool {
            let buffers = [Buffer(), Buffer()]
            (first, second) = (buffers[0], buffers[1])
            for (index, buffer) in buffers.enumerated() {
                store.add(BufferHolder(buffer: buffer), gray: .plain(), of: main, at: at(index), run: taken.run)
            }
        }
        XCTAssertNil(first)
        XCTAssertNotNil(second)
        store.drop(taken.hold)
        XCTAssertNil(second)
    }

    func testDroppingTheLastHoldEndsEveryWait() async throws {
        let taken = store.take(at: clock.now)
        store.watch([main], run: taken.run)
        let wait = Task { [store, clock] in try await store.nextFrame(of: 1, seenAfter: clock.start) {} }
        let arrivals = store.arrivals(of: 1)
        let reading = Task { await arrivals.reduce(0) { count, _ in count + 1 } }
        try await until { self.store.waitingCount == 2 }
        store.drop(taken.hold)
        await assertThrows(.off) { _ = try await wait.value }
        let count = await reading.value
        XCTAssertEqual(count, 0)
    }

    func testWhatComesLateFromAnEarlierRunIsIgnored() {
        let old = store.take(at: clock.now)
        store.watch([main], run: old.run)
        store.drop(old.hold)
        show(1, at: 0, run: old.run)
        XCTAssertNil(store.newest(of: 1))

        let new = store.take(at: clock.now)
        store.watch([main], run: new.run)
        show(1, at: 0, run: old.run)
        store.seen(main, at: clock.now, run: old.run)
        store.watch([side], run: old.run)
        store.end(.endedByUser, run: old.run)
        XCTAssertNil(store.newest(of: 1))
        XCTAssertEqual(store.run, new.run)
        XCTAssertNoThrow(try store.frame(of: 1, seenAfter: clock.now))
    }

    // MARK: - The start

    func testTheStartIsOverWhenEveryDisplayHasAFrame() async throws {
        let run = store.take(at: clock.now).run
        let starting = Task { [store, clock] in try await store.started(clock: clock) }
        try await clock.waitForSleepers(1)
        store.watch([main, side], run: run)
        show(1, at: 0, run: run)
        XCTAssertEqual(store.waitingCount, 1, "one is missing")
        show(1, on: side, at: 0, run: run)
        try await starting.value
    }

    func testTheStartGoesOnWithTheDisplaysThatHaveAFrameInTime() async throws {
        let run = store.take(at: clock.now).run
        let starting = Task { [store, clock] in try await store.started(clock: clock) }
        try await clock.waitForSleepers(1)
        store.watch([main, side], run: run)
        show(1, on: side, at: 0, run: run)
        await clock.advance(by: WatchTiming.start - .milliseconds(1))
        XCTAssertEqual(store.waitingCount, 1)
        await clock.advance(by: .milliseconds(1))
        try await starting.value
        XCTAssertEqual(store.displays, [side])
        show(1, at: 0, run: run)
        XCTAssertEqual(store.displays, [main, side], "it joins when it has one")
    }

    func testAStartWithoutAnyFrameFails() async throws {
        let run = store.take(at: clock.now).run
        let starting = Task { [store, clock] in try await store.started(clock: clock) }
        try await clock.waitForSleepers(1)
        store.watch([main], run: run)
        await clock.advance(by: WatchTiming.start)
        let result = await starting.result
        XCTAssertThrowsError(try result.get()) { error in
            guard case .failed = error as? LiveFeedError else { return XCTFail("\(error)") }
        }
    }

    func testAHopelessStartFailsAtOnceWithItsReason() async throws {
        let run = store.take(at: clock.now).run
        let starting = Task { [store, clock] in try await store.started(clock: clock) }
        try await clock.waitForSleepers(1)
        store.endStart(because: .failed("macOS said no"), run: run)
        await assertThrows(.failed("macOS said no")) { try await starting.value }
    }

    func testASecondHoldWaitsForTheSameStart() async throws {
        store.watch([main], run: store.take(at: clock.now).run)
        await clock.advance(by: .milliseconds(900))
        _ = store.take(at: clock.now)
        let starting = Task { [store, clock] in try await store.started(clock: clock) }
        try await clock.waitForSleepers(1)
        await clock.advance(by: .milliseconds(100))
        let result = await starting.result
        XCTAssertThrowsError(try result.get())
    }

    func testALaterHoldDoesNotWaitForADisplayThatNeverHadAFrame() async throws {
        let run = store.take(at: clock.now).run
        XCTAssertThrowsError(try store.allDisplays()) { XCTAssertEqual($0 as? LiveFeedError, .off) }
        store.watch([main, side], run: run)
        show(1, at: 0, run: run)
        XCTAssertEqual(try store.allDisplays(), [main, side], "the late one as well")
        XCTAssertEqual(store.displays, [main])
        await clock.advance(by: .seconds(5))
        _ = store.take(at: clock.now)
        try await store.started(clock: clock)
    }

    // MARK: - The end

    func testAfterTheUserEndedItEveryCallSaysSoUntilTheNextHold() async throws {
        let old = store.take(at: clock.now)
        store.watch([main], run: old.run)
        show(1, at: 0, run: old.run)
        let wait = Task { [store, clock] in try await store.nextFrame(of: 1, seenAfter: clock.at(.seconds(1))) {} }
        try await until { self.store.waitingCount == 1 }
        store.end(.endedByUser, run: old.run)
        await assertThrows(.endedByUser) { _ = try await wait.value }
        XCTAssertNil(store.run, "nothing is to be captured")
        XCTAssertNil(store.newest(of: 1))
        XCTAssertEqual(store.displays, [])
        store.drop(old.hold)
        await assertThrows(.endedByUser) { [store, clock] in try await store.started(clock: clock) }
        XCTAssertThrowsError(try store.frame(of: 1, seenAfter: clock.start)) {
            XCTAssertEqual($0 as? LiveFeedError, .endedByUser)
        }
        XCTAssertThrowsError(try store.allDisplays()) { XCTAssertEqual($0 as? LiveFeedError, .endedByUser) }

        let new = store.take(at: clock.now)
        XCTAssertNotEqual(new.run, old.run)
        XCTAssertEqual(store.run, new.run)
        store.drop(new.hold)
        XCTAssertThrowsError(try store.frame(of: 1, seenAfter: clock.start)) {
            XCTAssertEqual($0 as? LiveFeedError, .off)
        }
    }

    func testAnOldHoldKeepsTheFeedOnThatANewOneBroughtBack() {
        let old = store.take(at: clock.now)
        store.end(.endedByUser, run: old.run)
        let new = store.take(at: clock.now)
        store.drop(new.hold)
        XCTAssertEqual(store.run, new.run)
        store.drop(old.hold)
        XCTAssertNil(store.run)
    }
}
