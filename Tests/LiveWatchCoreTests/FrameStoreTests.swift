import LiveWatchCore
import LiveWatchFakes
import XCTest

/// Who gets which frame, and when. Holds and the start are in `FrameStoreHoldTests`.
final class FrameStoreTests: FrameStoreTestCase {
    /// A feed that is on and has looked its displays up.
    @discardableResult
    private func turnOn(_ displays: [LiveDisplay]? = nil) -> Int {
        let run = store.take(at: clock.now).run
        store.watch(displays ?? [main, side], run: run)
        return run
    }

    // MARK: - The newest frame

    func testTheNewestFrameReplacesTheOneBefore() {
        let run = turnOn()
        XCTAssertNil(store.newest(of: 1))
        show(1, at: 0, run: run)
        show(2, at: 33, run: run)
        XCTAssertEqual(shade(of: store.newest(of: 1)), 2)
        XCTAssertEqual(store.newest(of: 1)?.capturedAt, at(33))
        XCTAssertNil(store.newest(of: 2))
        XCTAssertNil(store.newest(of: 99))
    }

    func testFramesNeverGoBackInTime() {
        let run = turnOn()
        show(2, at: 40, run: run)
        show(1, at: 39, run: run)
        XCTAssertEqual(shade(of: store.newest(of: 1)), 2)
        show(3, at: 40, run: run)
        XCTAssertEqual(shade(of: store.newest(of: 1)), 3, "what arrives later at the same time is newer")
    }

    func testNumbersCountUpOverAllDisplays() throws {
        let run = turnOn()
        show(1, at: 0, run: run)
        let first = try XCTUnwrap(store.newest(of: 1))
        show(1, on: side, at: 0, run: run)
        let second = try XCTUnwrap(store.newest(of: 2))
        show(1, at: 33, run: run)
        let third = try XCTUnwrap(store.newest(of: 1))
        XCTAssertLessThan(first.serial, second.serial)
        XCTAssertLessThan(second.serial, third.serial)
    }

    func testAFrameThatStaysTrueKeepsItsNumberAndTime() throws {
        let run = turnOn()
        show(1, at: 0, run: run)
        let shown = try XCTUnwrap(store.newest(of: 1))
        store.seen(main, at: at(500), run: run)
        store.seen(main, at: at(200), run: run)
        let still = try XCTUnwrap(store.newest(of: 1))
        XCTAssertEqual(still.serial, shown.serial)
        XCTAssertEqual(still.capturedAt, at(0))
        XCTAssertEqual(still.seenAt, at(500))
    }

    func testOnlyTheFrameThatWasComparedStaysTrue() throws {
        let run = turnOn()
        show(1, at: 0, run: run)
        let compared = try XCTUnwrap(store.newest(of: 1)).serial
        show(2, at: 33, run: run)
        store.seen(main, at: at(66), serial: compared, run: run)
        XCTAssertEqual(store.newest(of: 1)?.seenAt, at(33))
    }

    // MARK: - Displays

    func testADisplayIsListedOnceItHasAFrameTheMainOneFirst() {
        let run = turnOn()
        XCTAssertEqual(store.displays, [])
        show(1, on: side, at: 0, run: run)
        XCTAssertEqual(store.displays, [side])
        show(1, at: 5, run: run)
        XCTAssertEqual(store.displays, [main, side])
    }

    func testAnUnpluggedDisplayIsGone() async {
        let run = turnOn()
        show(1, at: 0, run: run)
        show(1, on: side, at: 0, run: run)
        store.watch([main], run: run)
        XCTAssertEqual(store.displays, [main])
        XCTAssertNil(store.newest(of: 2))
        XCTAssertNotNil(store.newest(of: 1), "the other one keeps its frame")
        XCTAssertThrowsError(try store.frame(of: 2, seenAfter: at(0))) {
            XCTAssertEqual($0 as? LiveFeedError, .noSuchDisplay)
        }
        show(9, on: side, at: 50, run: run)
        XCTAssertNil(store.newest(of: 2), "a late frame does not bring it back")
    }

    func testADisplayThatChangedLosesItsFrameButStaysListed() {
        let run = turnOn([main])
        show(1, at: 0, run: run)
        let moved = LiveDisplay.madeUp(id: 1, x: 100)
        store.watch([moved], run: run)
        XCTAssertEqual(store.displays, [moved])
        XCTAssertNil(store.newest(of: 1), "its pixels would be put in the wrong place")
        show(2, at: 10, run: run)
        XCTAssertNil(store.newest(of: 1), "a frame of the display as it was")
        show(3, on: moved, at: 20, run: run)
        XCTAssertEqual(shade(of: store.newest(of: 1)), 3)
    }

    // MARK: - A frame that is new enough

    func testAFrameThatIsNewEnoughIsThereAtOnce() throws {
        let run = turnOn()
        XCTAssertNil(try store.frame(of: 1, seenAfter: at(0)))
        show(1, at: 0, run: run)
        store.seen(main, at: at(50), run: run)
        XCTAssertEqual(shade(of: try store.frame(of: 1, seenAfter: at(50))), 1)
        XCTAssertNil(try store.frame(of: 1, seenAfter: at(51)))
    }

    func testWaitingEndsWithTheFrameOrWithTheNewsThatNothingChanged() async throws {
        let run = turnOn()
        show(1, at: 0, run: run)
        for isNew in [true, false] {
            let moment = at(isNew ? 10 : 100)
            let wait = Task { [store] in try await store.nextFrame(of: 1, seenAfter: moment) {} }
            try await until { self.store.waitingCount == 1 }
            store.seen(main, at: moment - .milliseconds(1), run: run)
            XCTAssertEqual(store.waitingCount, 1, "one millisecond too old")
            if isNew { show(2, at: 10, run: run) } else { store.seen(main, at: moment, run: run) }
            let frame = try await wait.value
            XCTAssertEqual(shade(of: frame), 2)
            XCTAssertGreaterThanOrEqual(frame.seenAt, moment)
        }
    }

    func testTheHelperIsCalledOffWhenTheFrameComes() async throws {
        let run = turnOn()
        let log = CallLog()
        let wait = Task { [store, clock] in
            try await store.nextFrame(of: 1, seenAfter: clock.start) {
                do { try await clock.sleep(until: clock.at(.seconds(1))) } catch { log.add("called off") }
            }
        }
        try await clock.waitForSleepers(1)
        show(1, at: 0, run: run)
        _ = try await wait.value
        try await until { log.all == ["called off"] }
    }

    func testAnErrorOfTheHelperEndsTheWait() async throws {
        turnOn()
        do {
            _ = try await store.nextFrame(of: 1, seenAfter: at(0)) { throw LiveFeedError.failed("no") }
            XCTFail("there is no frame")
        } catch {
            XCTAssertEqual(error as? LiveFeedError, .failed("no"))
        }
        XCTAssertEqual(store.waitingCount, 0)
    }

    func testWaitingEndsWhenTheDisplayGoes() async throws {
        let run = turnOn()
        let wait = Task { [store, clock] in try await store.nextFrame(of: 2, seenAfter: clock.start) {} }
        try await until { self.store.waitingCount == 1 }
        store.watch([main], run: run)
        await assertThrows(.noSuchDisplay) { _ = try await wait.value }
    }

    func testACancelledWaitEnds() async throws {
        turnOn()
        let wait = Task { [store, clock] in try await store.nextFrame(of: 1, seenAfter: clock.start) {} }
        try await until { self.store.waitingCount == 1 }
        wait.cancel()
        let early = Task { [store, clock] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await store.nextFrame(of: 1, seenAfter: clock.start) {}
        }
        for work in [wait, early] {
            let result = await work.result
            XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        }
        XCTAssertEqual(store.waitingCount, 0)
    }

    // MARK: - Readers

    func testAReaderGetsTheNewestFrameAndThenEveryNewOne() async {
        let run = turnOn()
        show(1, at: 0, run: run)
        show(2, at: 33, run: run)
        var reader = store.arrivals(of: 1).makeAsyncIterator()
        let first = await reader.next()
        XCTAssertEqual(shade(of: first), 2)
        store.seen(main, at: at(66), run: run)
        show(3, at: 99, run: run)
        let second = await reader.next()
        XCTAssertEqual(shade(of: second), 3, "staying the same is not a new picture")
    }

    func testASlowReaderMissesPicturesButGetsTheNewest() async {
        let run = turnOn()
        show(1, at: 0, run: run)
        var reader = store.arrivals(of: 1).makeAsyncIterator()
        _ = await reader.next()
        for shade in 2...5 { show(UInt8(shade), at: shade * 33, run: run) }
        let next = await reader.next()
        XCTAssertEqual(shade(of: next), 5)
    }

    func testAReaderWaitsForTheNextPicture() async throws {
        let run = turnOn()
        let arrivals = store.arrivals(of: 1)
        let shades = Task { await arrivals.reduce(into: [UInt8]()) { $0.append($1.gray[0, 0]) } }
        for shade in 1...3 {
            try await until { self.store.waitingCount == 1 }
            show(UInt8(shade), at: shade, run: run)
        }
        try await until { self.store.waitingCount == 1 }
        store.watch([side], run: run)
        let all = await shades.value
        XCTAssertEqual(all, [1, 2, 3], "and it ends with its display")
    }

    func testAReaderStaysWithADisplayThatChanged() async {
        let run = turnOn([main])
        show(1, at: 0, run: run)
        var reader = store.arrivals(of: 1).makeAsyncIterator()
        _ = await reader.next()
        let moved = LiveDisplay.madeUp(id: 1, x: 100)
        store.watch([moved], run: run)
        show(2, on: moved, at: 33, run: run)
        let next = await reader.next()
        XCTAssertEqual(next?.display, moved)
    }

    func testAReaderOfAnOldRunDoesNotSlipIntoTheNext() async {
        let first = store.take(at: clock.now)
        store.watch([main], run: first.run)
        show(1, at: 0, run: first.run)
        var reader = store.arrivals(of: 1).makeAsyncIterator()
        _ = await reader.next()
        store.drop(first.hold)
        show(2, at: 33, run: turnOn())
        let next = await reader.next()
        XCTAssertNil(next)
    }

    func testThereIsNothingToReadWithoutTheDisplay() async {
        var off = store.arrivals(of: 1).makeAsyncIterator()
        turnOn()
        var unknown = store.arrivals(of: 99).makeAsyncIterator()
        let (nothing, neither) = (await off.next(), await unknown.next())
        XCTAssertNil(nothing)
        XCTAssertNil(neither)
    }

    func testACancelledReaderEnds() async throws {
        turnOn()
        let arrivals = store.arrivals(of: 1)
        let reading = Task { await arrivals.reduce(0) { count, _ in count + 1 } }
        try await until { self.store.waitingCount == 1 }
        reading.cancel()
        let count = await reading.value
        XCTAssertEqual(count, 0)
        XCTAssertEqual(store.waitingCount, 0)
    }

    // MARK: - From many threads

    func testReadingAndWritingAtTheSameTime() async throws {
        let run = turnOn()
        let (store, main, clock) = (store, main, clock)
        let arrivals = store.arrivals(of: 1)
        let serials = Task { await arrivals.reduce(into: [Int]()) { $0.append($1.serial) } }
        await withTaskGroup(of: Void.self) { group in
            for lane in 0..<4 {
                group.addTask {
                    for step in 0..<200 {
                        let moment = clock.at(.milliseconds(step))
                        let gray = GrayImage.plain(width: 8, height: 8, shade: UInt8(lane))
                        store.add(MadeUpPicture(serial: step), gray: gray, of: main, at: moment, run: run)
                        store.seen(main, at: moment, run: run)
                        _ = try? await store.nextFrame(of: 1, seenAfter: moment) {}
                        _ = store.newest(of: 1)
                    }
                }
            }
        }
        store.watch([side], run: run)
        let all = await serials.value
        XCTAssertEqual(all, all.sorted())
        XCTAssertEqual(Set(all).count, all.count, "no picture twice")
    }
}
