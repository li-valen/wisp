@testable import LiveWatch
import LiveWatchCore
import LiveWatchFakes
import XCTest

/// Which frame there is, how old it may be, and when a single picture is taken.
final class LiveScreenFrameTests: LiveScreenTestCase {
    private var pictures: [String] { asked.filter { $0.hasPrefix("picture") } }

    /// Asks for the main display as it is 10 ms from now, and comes back when it is waiting for the stream.
    private func askInAMoment() async throws -> Task<LiveFrame, Error> {
        await clock.advance(by: .milliseconds(10))
        let moment = clock.now
        let asking = Task { [feed] in try await feed.frame(of: 1, seenAfter: moment) }
        try await sleeper(until: moment + WatchTiming.frameWait)
        return asking
    }

    private func isLike(_ color: MadeUpColor, _ frame: LiveFrame?) -> Bool {
        frame.map { abs(Double($0.gray[5, 5]) - color.luma) <= 1 } ?? false
    }

    // MARK: - What the stream sends

    func testANewPictureIsTheNewestFrameAtOnce() async throws {
        try await turnOn()
        let before = try XCTUnwrap(feed.newest(of: 1))
        try screens.stream(of: main).show(.brick, at: at(33))
        let frame = try XCTUnwrap(feed.newest(of: 1))
        XCTAssertGreaterThan(frame.serial, before.serial)
        XCTAssertEqual(frame.capturedAt, at(33))
        XCTAssertEqual(frame.display, main)
        XCTAssertTrue(isLike(.brick, frame))
        XCTAssertTrue(isLike(.white, feed.newest(of: 2)))
        XCTAssertTrue(try Unpacked(frame.picture.jpeg(of: main.bounds, pointer: nil)).shows(.brick, x: 9, y: 9))
    }

    func testNothingNewOnlyKeepsTheFrameTrue() async throws {
        try await turnOn()
        let before = try XCTUnwrap(feed.newest(of: 1))
        let stream = try screens.stream(of: main)
        stream.send(.still(at: at(400)))
        XCTAssertEqual(feed.newest(of: 1)?.seenAt, at(400))
        await clock.advance(by: .milliseconds(500))
        stream.send(.still(at: nil))
        let after = try XCTUnwrap(feed.newest(of: 1))
        XCTAssertEqual(after.seenAt, at(500), "without a time of its own, the moment it arrived")
        XCTAssertEqual(after.serial, before.serial)
        XCTAssertEqual(after.capturedAt, before.capturedAt)
    }

    func testAPictureWithTheSamePixelsIsNotNew() async throws {
        try await turnOn()
        let arrivals = feed.arrivals(of: 1)
        var reader = arrivals.makeAsyncIterator()
        _ = await reader.next()
        let before = try XCTUnwrap(feed.newest(of: 1))
        let stream = try screens.stream(of: main)
        for moment in [33, 66, 99] { try stream.show(.white, at: at(moment)) }
        let same = try XCTUnwrap(feed.newest(of: 1))
        XCTAssertEqual(same.serial, before.serial)
        XCTAssertEqual(same.seenAt, at(99))
        try stream.show(.brick, at: at(132))
        let next = await reader.next()
        XCTAssertTrue(isLike(.brick, next), "the three others were never sent")
    }

    func testAPictureWithoutATimeIsFromNow() async throws {
        try await turnOn()
        await clock.advance(by: .milliseconds(70))
        try screens.stream(of: main).send(.picture(MadeUpBuffer.planes { _, _ in .brick }, at: nil, row: 0))
        XCTAssertEqual(feed.newest(of: 1)?.capturedAt, at(70))
    }

    func testReadersSeeEachNewPictureUntilTheFeedGoesOff() async throws {
        let hold = try await turnOn()
        let arrivals = feed.arrivals(of: 1)
        let count = CallLog()
        let reading = Task { for await frame in arrivals { count.add("\(frame.capturedAt == self.at(33))") } }
        try await until { count.all.count == 1 }
        try screens.stream(of: main).show(.brick, at: at(33))
        try await until { count.all.count == 2 }
        await feed.release(hold)
        await reading.value
        XCTAssertEqual(count.all, ["false", "true"])
    }

    // MARK: - A frame that is new enough

    func testAFreshFrameCostsNothing() async throws {
        try await turnOn()
        let frame = try await feed.frame(of: 1, seenAfter: clock.start)
        XCTAssertEqual(frame.serial, feed.newest(of: 1)?.serial)
        XCTAssertEqual(pictures, [])
    }

    func testTheStreamIsGivenAMomentFirst() async throws {
        try await turnOn()
        let asking = try await askInAMoment()
        await clock.advance(by: WatchTiming.frameWait - .milliseconds(1))
        try screens.stream(of: main).send(.still(at: at(33)))
        let frame = try await self.value(of: asking)
        XCTAssertEqual(frame.seenAt, at(33))
        XCTAssertEqual(pictures, [])
    }

    func testASilentStreamIsReplacedByOnePictureFromThatMoment() async throws {
        try await turnOn()
        screens.answerPictures(with: .success(try MadeUpBuffer.planes { _, _ in .sea }))
        await clock.advance(by: .seconds(9))
        let asking = try await askInAMoment()
        await clock.advance(by: WatchTiming.frameWait)
        let frame = try await self.value(of: asking)
        XCTAssertTrue(isLike(.sea, frame))
        XCTAssertEqual(frame.capturedAt, at(9_060), "when it was asked for, not when it came")
        XCTAssertEqual(times(of: "picture 1"), ["9060"])
        XCTAssertEqual(feed.newest(of: 1)?.serial, frame.serial)
    }

    func testAPictureOfAnUnchangedScreenIsTheSameFrame() async throws {
        try await turnOn()
        let before = try XCTUnwrap(feed.newest(of: 1))
        screens.answerPictures(with: .success(try MadeUpBuffer.planes()))
        let asking = try await askInAMoment()
        await clock.advance(by: WatchTiming.frameWait)
        let frame = try await self.value(of: asking)
        XCTAssertEqual(frame.serial, before.serial)
        XCTAssertEqual(frame.seenAt, at(60))
    }

    func testAPictureIsNeverOlderThanTheMomentAskedAbout() async throws {
        try await turnOn()
        screens.answerPictures(with: .success(try MadeUpBuffer.planes { _, _ in .sea }))
        let asking = Task { [feed, clock] in try await feed.frame(of: 1, seenAfter: clock.at(.milliseconds(300))) }
        try await sleeper(until: at(350))
        await clock.advance(by: .milliseconds(349))
        XCTAssertEqual(pictures, [])
        await clock.advance(by: .milliseconds(1))
        let frame = try await self.value(of: asking)
        XCTAssertEqual(frame.capturedAt, at(350))
    }

    func testTheStreamMayStillAnswerWhileThePictureIsBeingTaken() async throws {
        try await turnOn()
        await screens.pictureGate.close()
        let asking = try await askInAMoment()
        await clock.advance(by: WatchTiming.frameWait)
        try await until { self.pictures == ["picture 1"] }
        await clock.advance(by: .milliseconds(5))
        try screens.stream(of: main).show(.brick, at: clock.now)
        let frame = try await self.value(of: asking)
        XCTAssertTrue(isLike(.brick, frame), "nobody waits for the picture any more")
        screens.answerPictures(with: .success(try MadeUpBuffer.planes { _, _ in .sea }))
        await screens.pictureGate.open()
        try await settle()
        XCTAssertTrue(isLike(.brick, feed.newest(of: 1)), "the picture is older than that")
    }

    func testAFailedPictureIsReported() async throws {
        try await turnOn()
        screens.answerPictures(with: .failure(.failed("no luck")))
        let asking = try await askInAMoment()
        await clock.advance(by: WatchTiming.frameWait)
        await assertThrows(.failed("no luck")) { _ = try await self.value(of: asking) }
        XCTAssertEqual(screens.capturing.count, 2, "the streams go on")
    }

    func testNoPictureWithoutPermission() async throws {
        try await turnOn()
        let asking = try await askInAMoment()
        screens.allow(false)
        await clock.advance(by: WatchTiming.frameWait)
        await assertThrows(.notAllowed) { _ = try await self.value(of: asking) }
        XCTAssertEqual(pictures, [], "or macOS would put up a prompt")
        try await until { self.screens.capturing.isEmpty }
    }

    func testAnUnknownDisplay() async throws {
        try await turnOn()
        await assertThrows(.noSuchDisplay) { [feed, clock] in _ = try await feed.frame(of: 7, seenAfter: clock.start) }
        XCTAssertNil(feed.newest(of: 7))
    }

    func testAskingCanBeCancelled() async throws {
        try await turnOn()
        let asking = try await askInAMoment()
        asking.cancel()
        let result = await asking.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        await clock.advance(by: .milliseconds(100))
        XCTAssertEqual(pictures, [])
    }

    func testTheEndOfTheFeedEndsTheWait() async throws {
        let hold = try await turnOn()
        let asking = try await askInAMoment()
        await feed.release(hold)
        await assertThrows(.off) { _ = try await self.value(of: asking) }
    }
}
