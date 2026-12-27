import CoreGraphics
@testable import LiveWatch
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// A question over the real `LiveScreen`: how it begins, how it ends, and what it never leaves out.
final class LiveQuestionTests: LiveScreenTestCase {
    @MainActor
    private func question(_ displays: [LiveDisplay]) -> LiveQuestion {
        screens.connect(displays)
        let log = CallLog()
        let tools = HandsTools(
            listing: FakeListing(log: log), hands: MadeUpHands(), settling: FakeEventSettling(log: log, clock: clock),
            watcher: MadeUpWatcher(), poster: Nobody()
        )
        return LiveParts(feed: feed, tools: tools, clock: noting) { .zero }.question()
    }

    private func look(_ question: LiveQuestion) -> Task<FirstLook, Error> {
        Task { [clock] in try await question.look(seenAfter: clock.now, pointer: CGPoint(x: 5, y: 5)) }
    }

    /// The user clicks Stop in the menu bar while still talking. "Off" would let the camera take the pictures.
    @MainActor
    func testARecordingEndedByTheUserStaysEnded() async throws {
        let question = question([main])
        try await until { self.screens.capturing.count == 1 }
        try screens.stream(of: main).show(.white, at: clock.now)
        _ = try await value(of: look(question))
        try screens.stream(of: main).fail(.endedByUser)
        try await until { self.feed.displays.isEmpty }
        await assertThrows(.endedByUser) { _ = try await question.look(seenAfter: self.clock.now, pointer: .zero) }
        XCTAssertFalse(asked.contains { $0.hasPrefix("picture") }, "no single picture either")
        await question.end()
    }

    /// The stream of the main display fails once, and is only tried again after a second. The other one is there at once.
    @MainActor
    func testADisplayWhoseStreamIsLateIsNotLeftOut() async throws {
        screens.answerPictures(with: .success(try MadeUpBuffer.planes()))
        screens.failToStart(main, .failed("once"))
        let question = question([main, side])
        try await until { self.screens.capturing.count == 1 }
        try screens.stream(of: side).show(.white, at: clock.now)
        let looking = look(question)
        try await sleeper(until: at(1000))
        await clock.advance(by: WatchTiming.start)
        try screens.stream(of: side).send(.still(at: clock.now))
        try await sleeper(until: at(1050))
        await clock.advance(by: WatchTiming.frameWait)
        let pictures = try await value(of: looking).pictures
        XCTAssertEqual(pictures.map(\.screen), [main.numbered(1), side.numbered(2)])
        XCTAssertEqual(feed.displays, [main, side], "and from now on it is there")
        await question.end()
    }

    /// If not even a single picture works, the question must not be asked about the other screen alone.
    @MainActor
    func testADisplayThatCannotBeSeenIsAnError() async throws {
        screens.failToStart(main, .failed("never"))
        let question = question([main, side])
        try await until { self.screens.capturing.count == 1 }
        try screens.stream(of: side).show(.white, at: clock.now)
        let looking = look(question)
        try await sleeper(until: at(1000))
        await clock.advance(by: WatchTiming.start)
        try await sleeper(until: at(1050))
        await clock.advance(by: WatchTiming.frameWait)
        await assertThrows(.failed("the test has no picture")) { _ = try await self.value(of: looking) }
        await question.end()
    }

    /// Stop, right after a typed question. The end only comes once the look has given up waiting.
    @MainActor
    func testStopWhileTheStreamsStartIsHeardAtOnce() async throws {
        let question = question([main])
        try await until { self.screens.capturing.count == 1 }
        let others = look(question)
        let reply = look(question)
        reply.cancel()
        let ended = CallLog()
        Task {
            if case let .failure(error) = await reply.result { ended.add("\(type(of: error))") }
        }
        try await until { ended.all == ["CancellationError"] }
        XCTAssertEqual(screens.capturing.count, 1, "a head start may still be waiting for it")
        await question.end()
        XCTAssertEqual(clock.now, clock.start)
        try await until { self.screens.capturing.isEmpty }
        do {
            _ = try await value(of: others)
            XCTFail("the question is over")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }
}

private struct Nobody: EventPosting {
    func post(_ event: InputEvent) throws {}
}
