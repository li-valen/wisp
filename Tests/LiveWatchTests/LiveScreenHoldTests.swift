@testable import LiveWatch
import LiveWatchCore
import LiveWatchFakes
import XCTest

/// When the screen is captured, and that it is not at any other time.
final class LiveScreenHoldTests: LiveScreenTestCase {
    // MARK: - On and off

    func testNothingIsAskedOfMacOSBeforeTheFirstHold() async throws {
        XCTAssertEqual(feed.displays, [])
        XCTAssertNil(feed.newest(of: 1))
        await assertThrows(.off) { [feed, clock] in _ = try await feed.frame(of: 1, seenAfter: clock.start) }
        var arrivals = feed.arrivals(of: 1).makeAsyncIterator()
        let none = await arrivals.next()
        XCTAssertNil(none)
        XCTAssertEqual(screens.log.all, [])
        XCTAssertEqual(screens.listenerCount, 0)
    }

    func testAHoldStartsOneStreamForEachDisplayAndTheLastReleaseStopsThem() async throws {
        let hold = try await turnOn()
        XCTAssertEqual(asked.first, "find")
        XCTAssertEqual(asked.dropFirst().sorted(), ["start 1", "start 2"])
        XCTAssertEqual(feed.displays, [main, side])
        XCTAssertNotNil(feed.newest(of: 2))

        await feed.release(hold)
        XCTAssertEqual(screens.capturing.count, 0, "stopped when release returns")
        XCTAssertEqual(asked.filter { $0.hasPrefix("stop") }.sorted(), ["stop 1", "stop 2"])
        XCTAssertEqual(feed.displays, [])
        XCTAssertNil(feed.newest(of: 1))
        await assertThrows(.off) { [feed, clock] in _ = try await feed.frame(of: 1, seenAfter: clock.start) }
    }

    func testNothingGoesOnAfterTheLastRelease() async throws {
        let hold = try await turnOn()
        let stream = try screens.stream(of: main)
        await feed.release(hold)
        let before = screens.log.all
        try stream.show(.brick, at: at(50))
        stream.fail(.failed("too late"))
        screens.tell(.woke)
        screens.tell(.displays)
        await clock.advance(by: .seconds(10))
        try await settle()
        XCTAssertEqual(screens.log.all, before)
        XCTAssertNil(feed.newest(of: 1))
    }

    func testTheFeedStaysOnForAsLongAsSomeoneHoldsIt() async throws {
        let old = try await turnOn()
        let new = try await feed.hold()
        XCTAssertNotEqual(old, new)
        await feed.release(old)
        await feed.release(old)
        XCTAssertEqual(screens.capturing.count, 2)
        XCTAssertNotNil(feed.newest(of: 1))
        await feed.release(new)
        await feed.release(new)
        XCTAssertEqual(screens.capturing.count, 0)
        XCTAssertEqual(asked.filter { $0 == "find" }.count, 1)
    }

    func testItCanBeTurnedOnAgain() async throws {
        await feed.release(try await turnOn())
        let hold = try await turnOn()
        XCTAssertEqual(screens.streams.count, 4)
        XCTAssertEqual(screens.capturing.count, 2)
        await feed.release(hold)
        XCTAssertEqual(screens.capturing.count, 0)
    }

    func testAFeedNobodyKeepsStopsToo() async throws {
        var feed: LiveScreen? = LiveScreen(screens: screens, clock: clock)
        let hold = Task { [feed] in try await feed?.hold() }
        try await until { self.screens.capturing.count == 2 }
        for display in [main, side] { try screens.stream(of: display).show(.white, at: clock.now) }
        _ = try await self.value(of: hold)
        feed = nil
        try await until { self.screens.capturing.isEmpty }
    }

    // MARK: - Permission

    func testWithoutPermissionMacOSIsNotAskedForAnything() async throws {
        screens.allow(false)
        await assertThrows(.notAllowed) { [feed] in _ = try await feed.hold() }
        XCTAssertEqual(screens.log.all, [], "or it would put up a prompt")
        screens.allow(true)
        try await turnOn()
    }

    func testAPermissionThatTurnsOutToBeMissing() async throws {
        screens.failToFind(.notAllowed)
        await assertThrows(.notAllowed) { [feed] in _ = try await feed.hold() }
        await clock.advance(by: .seconds(5))
        XCTAssertEqual(times(of: "find"), ["0"])
    }

    // MARK: - The start

    func testTheStartWaitsASecondForASlowDisplayThatJoinsLater() async throws {
        let hold = startHolding()
        try await until { self.screens.capturing.count == 2 }
        try screens.stream(of: side).show(.white, at: clock.now)
        try await sleeper(until: at(1000))
        await clock.advance(by: .seconds(1))
        _ = try await self.value(of: hold)
        XCTAssertEqual(feed.displays, [side])
        try screens.stream(of: main).show(.white, at: clock.now)
        XCTAssertEqual(feed.displays, [main, side])
    }

    func testAStartWithoutAnyFrameFailsAndStopsEverything() async throws {
        let hold = startHolding()
        try await until { self.screens.capturing.count == 2 }
        try await sleeper(until: at(1000))
        await clock.advance(by: .seconds(1))
        await assertThrows(.failed("no picture came in time")) { _ = try await self.value(of: hold) }
        try await until { self.screens.capturing.isEmpty }
        await assertThrows(.off) { [feed, clock] in _ = try await feed.frame(of: 1, seenAfter: clock.start) }
    }

    func testTheStartIsNotHeldUpByMacOSNotAnswering() async throws {
        for (count, gate) in [screens.findGate, screens.startGate].enumerated() {
            await gate.close()
            let hold = startHolding()
            try await sleeper(until: at((count + 1) * 1000))
            await clock.advance(by: .seconds(1))
            await assertThrows(.failed("no picture came in time")) { _ = try await self.value(of: hold) }
            await gate.open()
            try await settle()
            XCTAssertEqual(screens.capturing.count, 0, "what comes up late goes down again")
        }
    }

    func testTheReasonOfAFailedStartArrivesAtOnce() async throws {
        screens.failToFind(.failed("no answer"))
        await assertThrows(.failed("no answer")) { [feed] in _ = try await feed.hold() }
        screens.failToFind(nil)
        screens.connect([])
        await assertThrows(.failed("there is no display")) { [feed] in _ = try await feed.hold() }
        screens.connect([main, side])
        screens.failToStart(main, .failed("broken"))
        screens.failToStart(side, .failed("broken"))
        await assertThrows(.failed("broken")) { [feed] in _ = try await feed.hold() }
        XCTAssertEqual(clock.now, clock.start)
    }

    func testASecondHoldDuringTheStartWaitsForTheSameStart() async throws {
        let holds = [startHolding(), startHolding()]
        try await until { self.screens.capturing.count == 2 }
        for display in [main, side] { try screens.stream(of: display).show(.white, at: clock.now) }
        let (first, second) = (try await self.value(of: holds[0]), try await self.value(of: holds[1]))
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(screens.streams.count, 2)
    }

    // MARK: - Cancelling

    func testACancelledHoldIsNoHold() async throws {
        let hold = startHolding()
        try await until { self.screens.capturing.count == 2 }
        hold.cancel()
        let result = await hold.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        try await until { self.screens.capturing.isEmpty }
    }

    func testTheOtherHoldGoesOnWhenOneIsCancelled() async throws {
        let holds = [startHolding(), startHolding()]
        try await settle()
        holds[0].cancel()
        _ = await holds[0].result
        try await until { self.screens.capturing.count == 2 }
        for display in [main, side] { try screens.stream(of: display).show(.white, at: clock.now) }
        _ = try await self.value(of: holds[1])
        XCTAssertEqual(screens.capturing.count, 2)
    }

    func testAHoldCancelledBeforehandStartsNothing() async throws {
        let hold = Task { [feed] in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await feed.hold()
        }
        let result = await hold.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertEqual(screens.log.all, [])
    }

    func testAStreamThatIsStillStartingWhenAllIsOverIsStoppedOnceItRuns() async throws {
        await screens.startGate.close()
        let hold = startHolding()
        try await until { self.asked.contains("start 1") && self.asked.contains("start 2") }
        hold.cancel()
        _ = await hold.result
        await screens.startGate.open()
        try await until { self.asked.contains("stop 1") && self.asked.contains("stop 2") }
        XCTAssertEqual(screens.capturing.count, 0)
    }

    func testDisplaysFoundAfterTheEndAreNotCaptured() async throws {
        await screens.findGate.close()
        let hold = startHolding()
        try await until { self.asked == ["find"] }
        hold.cancel()
        _ = await hold.result
        await screens.findGate.open()
        try await settle()
        XCTAssertEqual(asked, ["find"])
    }

    func testANewHoldRightAfterTheLastReleaseGetsStreamsOfItsOwn() async throws {
        // The old streams may still be stopping when the new ones start, so each has to bring its own first picture.
        screens.beginStreams(with: try MadeUpBuffer.planes())
        for _ in 0..<20 {
            let old = try await self.value(of: startHolding())
            async let release: Void = feed.release(old)
            let new = try await self.value(of: startHolding())
            await release
            XCTAssertEqual(feed.displays, [main, side])
            await feed.release(new)
            try await until { self.screens.capturing.isEmpty }
        }
    }

    func testManyHoldsThatComeAndGoLeaveNothingRunning() async throws {
        screens.beginStreams(with: try MadeUpBuffer.planes())
        let feed = feed
        await withTaskGroup(of: Void.self) { group in
            for number in 0..<200 {
                group.addTask {
                    let holding = Task { try await feed.hold() }
                    if number.isMultiple(of: 3) { holding.cancel() }
                    guard let hold = try? await holding.value else { return }
                    if number.isMultiple(of: 5) { await Task.yield() }
                    let frame = try? await feed.frame(of: 1, seenAfter: feed.newest(of: 1)?.capturedAt ?? .now)
                    XCTAssertNotNil(frame, "someone holds the feed")
                    await feed.release(hold)
                }
            }
        }
        try await until { self.screens.capturing.isEmpty }
        try await settle()
        XCTAssertEqual(screens.capturing.count, 0)
        XCTAssertEqual(feed.displays, [])
        XCTAssertEqual(asked.filter { $0 == "start 1" }.count, asked.filter { $0 == "stop 1" }.count)
    }
}
