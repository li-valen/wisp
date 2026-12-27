import CoreGraphics
@testable import LiveWatch
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// A task over the real `LiveScreen`: how the watching begins, how it ends, and what it never leaves out.
final class LiveTaskTests: LiveScreenTestCase {
    @MainActor private var live: LiveParts?

    @MainActor
    private func task(_ displays: [LiveDisplay]) throws -> LiveTask {
        screens.connect(displays)
        let log = CallLog()
        let tools = HandsTools(
            listing: FakeListing(log: log), hands: MadeUpHands(), settling: FakeEventSettling(log: log, clock: clock),
            watcher: MadeUpWatcher(), poster: Nobody()
        )
        let live = LiveParts(feed: feed, tools: tools, clock: noting) { .zero }
        self.live = live
        XCTAssertEqual(asked, [], "nothing is asked of macOS before there is a task")
        return live.watch()
    }

    private func open(_ task: LiveTask, on displays: [LiveDisplay]) -> Task<Void, Error> {
        Task { try await task.open(on: displays.enumerated().map { $1.numbered($0 + 1) }) }
    }

    /// The user clicks Stop in the menu bar. "Off" would let the camera go on.
    @MainActor
    func testARecordingEndedByTheUserStaysEnded() async throws {
        let task = try task([main])
        let opening = open(task, on: [main])
        try await until { self.screens.capturing.count == 1 }
        try screens.stream(of: main).show(.white, at: clock.now)
        try await value(of: opening)
        try screens.stream(of: main).fail(.endedByUser)
        try await until { self.feed.displays.isEmpty }
        let gate = try XCTUnwrap(live).gate
        await assertThrows(.endedByUser) { _ = try await gate.pictures(of: 1) }
        XCTAssertFalse(asked.contains { $0.hasPrefix("picture") }, "no single picture either")
        await task.end()
    }

    /// The stream of the main display fails once, and is only tried again after a second. The other one is there at once.
    @MainActor
    func testADisplayWhoseStreamIsLateIsNotLeftOut() async throws {
        screens.answerPictures(with: .success(try MadeUpBuffer.planes()))
        screens.failToStart(main, .failed("once"))
        let task = try task([main, side])
        let opening = open(task, on: [side, main])
        try await until { self.screens.capturing.count == 1 }
        try screens.stream(of: side).show(.white, at: clock.now)
        try await sleeper(until: at(1000))
        await clock.advance(by: WatchTiming.start)
        try screens.stream(of: side).send(.still(at: clock.now))
        try await sleeper(until: at(1050))
        await clock.advance(by: WatchTiming.frameWait)
        try await value(of: opening)
        XCTAssertEqual(feed.displays, [main, side], "from now on both are there")
        await task.end()
    }

    /// If not even a single picture works, a click on that screen would be refused as if it were unplugged. So the live view stays off.
    @MainActor
    func testADisplayThatCannotBeSeenIsAnError() async throws {
        screens.failToStart(main, .failed("never"))
        let task = try task([main, side])
        let opening = open(task, on: [main, side])
        try await until { self.screens.capturing.count == 1 }
        try screens.stream(of: side).show(.white, at: clock.now)
        try await sleeper(until: at(1000))
        await clock.advance(by: WatchTiming.start)
        try await sleeper(until: at(1050))
        await clock.advance(by: WatchTiming.frameWait)
        await assertThrows(.failed("the test has no picture")) { try await self.value(of: opening) }
        let isOpen = try await XCTUnwrap(live).gate.isOpen
        XCTAssertFalse(isOpen)
        await task.end()
    }

    /// The task is over before macOS has even begun.
    @MainActor
    func testTheEndWhileTheStreamsStartIsHeardAtOnce() async throws {
        let task = try task([main])
        let opening = open(task, on: [main])
        try await until { self.screens.capturing.count == 1 }
        await task.end()
        XCTAssertEqual(clock.now, clock.start)
        try await until { self.screens.capturing.isEmpty }
        do {
            try await value(of: opening)
            XCTFail("the task is over")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }

    /// macOS shows its sign from "start" to "stop".
    @MainActor
    func testItCapturesFromTheBeginningOfTheTaskToItsEndAndNotAMomentLonger() async throws {
        let task = try task([main])
        let opening = open(task, on: [main])
        try await until { self.screens.capturing.count == 1 }
        try screens.stream(of: main).show(.white, at: clock.now)
        try await value(of: opening)
        await clock.advance(by: .milliseconds(700))
        await task.end()
        XCTAssertEqual(screens.capturing.count, 0)
        XCTAssertEqual([times(of: "start 1"), times(of: "stop 1")], [["0"], ["700"]])
        XCTAssertNil(feed.newest(of: main.id), "no picture is kept")
        try await settle()
        XCTAssertEqual(asked, ["find", "start 1", "stop 1"])
    }
}

private struct Nobody: EventPosting {
    func post(_ event: InputEvent) throws {}
}
