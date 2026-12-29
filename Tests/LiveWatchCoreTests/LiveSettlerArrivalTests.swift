import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// A wait in an app that never stops reporting changes, as a page with a map does. Only the pictures can say that it is over.
final class LiveSettlerArrivalTests: XCTestCase {
    private struct Screen: Sendable {
        let feed: FakeFeed
        let changes: ChangeWatch
        let settler: LiveSettler
    }

    private let clock = VirtualClock()
    private let limit = Int(HandsTiming.settle(.after(.wait())).limit / .milliseconds(1))
    private let rest = Int(WatchTiming.rest / .milliseconds(1))
    private let page = GrayImage.speckled(seed: 2)
    /// The title and the address of the new page are there, and nothing else.
    private let blank = GrayImage.plain().pasting(.speckled(width: 60, height: 8, seed: 3), x: 20, y: 4)

    // MARK: - It is over

    func testItIsOverOnceWhatCameStandsStill() async throws {
        try await expectAWait(on: await watching(), toTake: 500 + rest, showing: [(500, page)])
        try await expectAWait(.endOfWait, on: await watching(), toTake: 500 + rest, showing: [(500, page)])
    }

    /// A page that comes in pieces: the last of them counts.
    func testEveryPieceBeginsTheRestAnew() async throws {
        let half = page.painting(PixelRect(x: 160, y: 0, width: 160, height: 200), shade: 230)
        try await expectAWait(on: await watching(), toTake: 1300 + rest, showing: [(500, half), (1300, page)])
    }

    /// `open` has taken so long that the page is there when Claude's wait begins. It was written before anybody could know.
    func testWhatCameBeforeTheWaitOfTheSameReplyCounts() async throws {
        let screen = await watching()
        await screen.settler.begin()
        await clock.advance(by: .milliseconds(200))
        screen.feed.show(page, at: clock.now)
        await clock.advance(by: .milliseconds(300))
        try await expectAWait(on: screen, toTake: rest - 300, showing: [])
    }

    func testACursorThatBlinksHoldsNobodyUp() async throws {
        let cursor = page.painting(PixelRect(x: 90, y: 50, width: 2, height: 16), shade: 0)
        let blinks = [(1000, cursor), (1500, page), (1900, cursor)]
        try await expectAWait(on: await watching(), toTake: 1000 + rest, showing: [(500, page)] + blinks)
    }

    /// Somebody who reports nothing more is believed as before.
    func testWhereTheReportsEndItTakesNoLonger() async throws {
        try await expectAWait(on: await watching(reports: .milliseconds(900)), toTake: 900, showing: [(500, page)])
    }

    // MARK: - It is not over

    func testNothingNewIsNoReasonToEndIt() async throws {
        try await expectAWait(on: await watching(), toTake: limit, showing: [])
    }

    func testABlankPageHasNotLoaded() async throws {
        try await expectAWait(on: await watching(), toTake: 4000 + rest, showing: [(300, blank), (4000, page)])
        try await expectAWait(on: await watching(), toTake: limit, showing: [(300, blank)])
    }

    func testAWheelThatTurnsIsStillLoading() async throws {
        func wheel(_ time: Int) -> GrayImage { page.pasting(.speckled(width: 24, height: 24, seed: time), x: 150, y: 90) }
        let turning = stride(from: 400, through: 4400, by: 200).map { ($0, wheel($0)) }
        try await expectAWait(on: await watching(), toTake: 4600 + rest, showing: [(300, page)] + turning + [(4600, page)])
    }

    func testAButtonThatLightsUpIsNotWhatWasWaitedFor() async throws {
        let lit = GrayImage.speckled().painting(PixelRect(x: 40, y: 40, width: 60, height: 20), shade: 60)
        try await expectAWait(on: await watching(), toTake: limit, showing: [(100, lit)])
    }

    /// Claude has seen what is there, and asks to wait for something else.
    func testWhatClaudeHasSeenIsNoNews() async throws {
        let screen = await watching()
        await screen.settler.begin()
        await clock.advance(by: .milliseconds(100))
        screen.feed.show(page, at: clock.now)
        let look = ChangeAnswer(clock) { try await screen.settler.settle(.endOfTurn) }
        try await clock.waitForSleepers(1)
        await clock.advance(by: .seconds(11))
        try await look.value()
        let lit = page.painting(PixelRect(x: 40, y: 40, width: 60, height: 20), shade: 60)
        try await expectAWait(on: screen, toTake: limit, showing: [(500, lit)])
        try await expectAWait(on: screen, toTake: 600 + rest, showing: [(600, .speckled(seed: 4))])
    }

    func testBehindSomethingElseOnlyTheReportsCount() async throws {
        try await expectAWait(on: await watching(isInFront: false), toTake: limit, showing: [(500, page)], asking: 1)
    }

    // MARK: - Helpers

    /// A page that has stood still for five seconds, in an app that reports changes for as long as nobody waits any more.
    private func watching(reports: Duration = .seconds(10), isInFront: Bool = true) async -> Screen {
        let feed = FakeFeed()
        feed.show(.speckled(), at: clock.now)
        let changes = ChangeWatch(frames: feed, comparing: PictureDiff(), clock: clock)
        await changes.begin()
        await clock.advance(by: .seconds(5))
        let events = FakeEventSettling(log: CallLog(), clock: clock, duration: reports)
        return Screen(feed: feed, changes: changes, settler: LiveSettler(events: events, changes: changes, clock: clock) { isInFront })
    }

    /// To the millisecond. The pictures come so many milliseconds after its beginning.
    private func expectAWait(
        _ moment: SettleMoment = .after(.wait()), on screen: Screen, toTake expected: Int, showing pictures: [(Int, GrayImage)], asking questions: Int = 2,
        line: UInt = #line
    ) async throws {
        if moment == .endOfWait { await screen.settler.begin() }
        let begin = clock.now
        let answer = ChangeAnswer(clock) { try await screen.settler.settle(moment) }
        try await clock.waitForSleepers(questions)
        for (time, picture) in pictures {
            await clock.advance(by: clock.now.duration(to: begin + .milliseconds(time)))
            screen.feed.show(picture, at: clock.now)
            try await screen.changes.waitForQuestions(questions, on: clock)
        }
        await clock.advance(by: clock.now.duration(to: begin + .milliseconds(expected - 1)))
        XCTAssertNil(answer.at, "too early", line: line)
        await clock.advance(by: .milliseconds(1))
        try await answer.value()
        XCTAssertEqual(answer.at.map { begin.duration(to: $0) }, .milliseconds(expected), line: line)
    }
}
