@testable import LiveWatch
import LiveWatchCore
import LiveWatchFakes
import XCTest

/// Sleep, displays that come and go, streams that end, and a permission that is taken away.
final class LiveScreenTroubleTests: LiveScreenTestCase {
    private var finds: [String] { times(of: "find") }

    // MARK: - Streams that end

    func testAStreamThatMacOSStoppedStartsAgain() async throws {
        try await turnOn()
        await clock.advance(by: .seconds(10))
        let old = try screens.stream(of: main)
        let arrivals = feed.arrivals(of: 1)
        old.fail(.failed("stopped by the system"))
        try await until { self.screens.capturing.count == 2 }
        XCTAssertEqual(finds, ["0", "10000"])
        XCTAssertEqual(times(of: "start 2"), ["0"], "the other one was not touched")
        XCTAssertNotNil(feed.newest(of: 1), "an old frame is better than none, and says how old it is")
        try screens.stream(of: main).show(.brick, at: clock.now)
        XCTAssertEqual(feed.newest(of: 1)?.capturedAt, at(10_000))
        var reader = arrivals.makeAsyncIterator()
        let next = await reader.next()
        XCTAssertEqual(next?.capturedAt, at(10_000), "its readers go on")
    }

    func testItStartsAgainAtMostOnceASecond() async throws {
        try await turnOn([main])
        for _ in 0..<5 {
            try await until { !self.screens.capturing.isEmpty }
            try screens.stream(of: main).fail(.failed("again"))
            try await settle()
            await clock.advance(by: .milliseconds(500))
            await clock.advance(by: .milliseconds(500))
        }
        try await until { self.finds.count == 6 }
        XCTAssertEqual(finds, ["0", "1000", "2000", "3000", "4000", "5000"])
    }

    func testAStreamThatWillNotStartIsTriedAgainEverySecond() async throws {
        try await turnOn()
        await clock.advance(by: .seconds(10))
        screens.failToStart(main, .failed("not yet"))
        try screens.stream(of: main).fail(.failed("asleep"))
        try await until { self.finds.count == 2 }
        for _ in 0..<3 {
            try await settle()
            await clock.advance(by: .seconds(1))
        }
        XCTAssertEqual(finds, ["0", "10000", "11000", "12000", "13000"])
        screens.failToStart(main, nil)
        try await settle()
        await clock.advance(by: .seconds(1))
        try await until { self.screens.capturing.count == 2 }
        try await settle()
        await clock.advance(by: .seconds(10))
        XCTAssertEqual(finds.last, "14000", "and then it is left alone")
    }

    func testAFailedSearchIsRepeatedAndTheStreamsGoOn() async throws {
        try await turnOn()
        await clock.advance(by: .seconds(10))
        screens.failToFind(.failed("no answer"))
        screens.tell(.displays)
        try await until { self.finds.count == 2 }
        try await settle()
        XCTAssertEqual(screens.capturing.count, 2)
        XCTAssertEqual(feed.displays, [main, side])
        screens.failToFind(nil)
        await clock.advance(by: .seconds(1))
        try await until { self.finds.count == 3 }
    }

    func testFirstWordsOfANewStreamDoNotVouchForAnOldFrame() async throws {
        try await turnOn()
        await clock.advance(by: .seconds(10))
        try screens.stream(of: main).fail(.failed("stopped"))
        try await until { self.screens.capturing.count == 2 }
        try screens.stream(of: main).send(.still(at: nil))
        XCTAssertEqual(feed.newest(of: 1)?.seenAt, at(0), "it does not know what was there before it")
    }

    func testPicturesOfTheWrongSizeAreAnError() async throws {
        let hold = startHolding()
        try await until { self.screens.capturing.count == 2 }
        for display in [main, side] {
            try screens.stream(of: display).send(.picture(MadeUpBuffer.planes(width: 64, height: 40), at: nil, row: 0))
        }
        await assertThrows(.failed("a picture of 64 x 40 pixels came instead of 320 x 200")) {
            _ = try await self.value(of: hold)
        }
        try await until { self.screens.capturing.isEmpty }
    }

    // MARK: - Displays

    func testAnUnpluggedDisplayLeavesAndItsReadersEnd() async throws {
        try await turnOn()
        await clock.advance(by: .seconds(10))
        let arrivals = feed.arrivals(of: 2)
        let reading = Task { await arrivals.reduce(0) { count, _ in count + 1 } }
        screens.connect([main])
        try screens.stream(of: side).fail(.failed("the display is gone"))
        let count = await reading.value
        XCTAssertLessThanOrEqual(count, 1)
        XCTAssertEqual(feed.displays, [main])
        XCTAssertNil(feed.newest(of: 2))
        await assertThrows(.noSuchDisplay) { [feed, clock] in _ = try await feed.frame(of: 2, seenAfter: clock.start) }
        XCTAssertEqual(times(of: "start 1"), ["0"])
    }

    func testADisplayThatIsPluggedInJoins() async throws {
        try await turnOn([main])
        await clock.advance(by: .seconds(10))
        screens.connect([main, side])
        screens.tell(.displays)
        try await until { self.screens.capturing.count == 2 }
        XCTAssertEqual(feed.displays, [main])
        try screens.stream(of: side).show(.white, at: clock.now)
        XCTAssertEqual(feed.displays, [main, side])
    }

    func testADisplayThatMovedGetsANewStream() async throws {
        try await turnOn()
        await clock.advance(by: .seconds(10))
        let old = try screens.stream(of: side)
        let moved = LiveDisplay.madeUp(id: 2, x: -480)
        screens.connect([main, moved])
        screens.tell(.displays)
        try await until { !old.isCapturing && self.screens.capturing.count == 2 }
        XCTAssertEqual(feed.displays, [main, moved])
        XCTAssertNil(feed.newest(of: 2), "its frame said that it is somewhere else")
        try screens.stream(of: moved).show(.sea, at: clock.now)
        XCTAssertEqual(feed.newest(of: 2)?.display, moved)
        XCTAssertEqual(times(of: "start 1"), ["0"])
    }

    func testNewsWithoutAChangeChangesNothing() async throws {
        try await turnOn()
        await clock.advance(by: .seconds(10))
        for _ in 0..<5 { screens.tell(.displays) }
        try await until { self.finds.count == 2 }
        // Some of it came in time for that search, the rest is good for one more, also what comes while that one has to wait.
        try await settle()
        for _ in 0..<5 { screens.tell(.displays) }
        try await settle()
        for _ in 0..<5 { await clock.advance(by: .seconds(1)) }
        XCTAssertEqual(finds, ["0", "10000", "11000"])
        XCTAssertEqual(screens.streams.count, 2)
    }

    func testAfterSleepEveryStreamIsANewOne() async throws {
        try await turnOn()
        await clock.advance(by: .seconds(3600))
        let old = screens.streams
        screens.tell(.woke)
        try await until { self.screens.streams.count == 4 && self.screens.capturing.count == 2 }
        XCTAssertTrue(old.allSatisfy { !$0.isCapturing }, "one that seems alive may never send anything again")
        XCTAssertEqual(feed.displays, [main, side])
    }

    // MARK: - Wisp's own windows

    func testTheFilterIsRenewedOnceWispHasAWindow() async throws {
        screens.showWisp(isHidden: false)
        try await turnOn()
        await clock.advance(by: .seconds(1))
        try await until { self.finds.count == 2 }
        XCTAssertFalse(asked.contains("filter 1"))
        screens.showWisp(isHidden: true)
        try await settle()
        await clock.advance(by: .seconds(1))
        try await until { self.asked.contains("filter 1") && self.asked.contains("filter 2") }
        try await settle()
        await clock.advance(by: .seconds(10))
        XCTAssertEqual(finds, ["0", "1000", "2000"], "nobody looks again after that")
        XCTAssertEqual(screens.streams.count, 2, "the streams go on")
    }

    func testAStreamThatWasStillStartingGetsTheNewFilterLater() async throws {
        screens.showWisp(isHidden: false)
        try await turnOn([main])
        screens.connect([main, side])
        await screens.startGate.close()
        await clock.advance(by: .seconds(1))
        try await until { self.asked.contains("start 2") }
        screens.showWisp(isHidden: true)
        try await settle()
        await clock.advance(by: .seconds(1))
        try await until { self.asked.contains("filter 1") }
        await screens.startGate.open()
        try await until { self.screens.capturing.count == 2 }
        try await settle()
        await clock.advance(by: .seconds(1))
        try await until { self.asked.contains("filter 2") }
        XCTAssertEqual(asked.filter { $0 == "filter 1" }.count, 1)
    }

    // MARK: - The user and the permission

    func testTheUserEndsItForAllDisplays() async throws {
        let hold = try await turnOn()
        await clock.advance(by: .seconds(10))
        let asking = Task { [feed, clock] in try await feed.frame(of: 2, seenAfter: clock.now) }
        try await sleeper(until: at(10_050))
        try screens.stream(of: main).fail(.endedByUser)
        await assertThrows(.endedByUser) { _ = try await self.value(of: asking) }
        try await until { self.screens.capturing.isEmpty }
        screens.tell(.woke)
        await clock.advance(by: .seconds(10))
        try await settle()
        XCTAssertEqual(finds, ["0"], "it does not start again by itself")
        XCTAssertFalse(asked.contains { $0.hasPrefix("picture") })
        XCTAssertEqual(feed.displays, [])
        await feed.release(hold)
        await assertThrows(.endedByUser) { [feed, clock] in _ = try await feed.frame(of: 1, seenAfter: clock.start) }

        try await turnOn()
        XCTAssertNotNil(feed.newest(of: 1))
    }

    func testTheUserEndsItDuringTheStart() async throws {
        let hold = startHolding()
        try await until { self.screens.capturing.count == 2 }
        try screens.stream(of: main).fail(.endedByUser)
        await assertThrows(.endedByUser) { _ = try await self.value(of: hold) }
        try await until { self.screens.capturing.isEmpty }
    }

    func testAHoldFromBeforeTheUserEndedItCountsAgainWithTheNextOne() async throws {
        let old = try await turnOn()
        try screens.stream(of: main).fail(.endedByUser)
        try await until { self.screens.capturing.isEmpty }
        let new = try await turnOn()
        await feed.release(new)
        XCTAssertEqual(screens.capturing.count, 2)
        await feed.release(old)
        XCTAssertEqual(screens.capturing.count, 0)
    }

    func testAPermissionThatIsTakenAwayEndsIt() async throws {
        for isNoticedByStream in [true, false] {
            let hold = try await turnOn()
            await clock.advance(by: .seconds(10))
            if !isNoticedByStream { screens.allow(false) }
            try screens.stream(of: main).fail(isNoticedByStream ? .notAllowed : .failed("stopped"))
            try await until { self.screens.capturing.isEmpty }
            await assertThrows(.notAllowed) { [feed, clock] in _ = try await feed.frame(of: 2, seenAfter: clock.now) }
            await feed.release(hold)
            screens.allow(true)
        }
        XCTAssertEqual(finds.count, 2, "macOS is not asked again, or it would put up a prompt")
    }
}
