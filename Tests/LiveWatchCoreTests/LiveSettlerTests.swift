import CoreGraphics
import Foundation
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

final class LiveSettlerTests: XCTestCase {
    private let clock = VirtualClock()
    private let log = CallLog()
    private let click = HandCommand.click(.element(ElementID(1)))

    private func settler(events: Duration = .zero, changes: any ChangeWatching) -> LiveSettler {
        LiveSettler(events: FakeEventSettling(log: log, clock: clock, duration: events), changes: changes, clock: clock)
    }

    private func asked(_ moment: SettleMoment, events: Duration = .zero) async throws -> [String] {
        let changes = NotedChanges(log: log, clock: clock)
        let settler = settler(events: events, changes: changes)
        await settler.begin()
        try await settle(settler, moment, events: events)
        return log.all.filter { $0.hasPrefix("quiet") || $0.hasPrefix("appearance") }
    }

    private func settle(_ settler: LiveSettler, _ moment: SettleMoment, events: Duration) async throws {
        let work = Task { try await settler.settle(moment) }
        if events > .zero {
            try await clock.waitForSleepers(1)
            await clock.advance(by: events)
        }
        try await work.value
    }

    // MARK: - What it asks the pictures. The times are those of HANDS.md, so that tuning them there breaks nothing here.

    private func ms(_ duration: Duration) -> Int { Int((duration / .milliseconds(1)).rounded()) }

    private func quiet(_ moment: SettleMoment, since step: Int = 0, until end: Duration? = nil) -> String {
        let times = HandsTiming.settle(moment)
        let end = end.map(ms) ?? step + ms(times.limit)
        return "quiet for \(ms(max(times.quiet, WatchTiming.still))) since \(step) until \(end)"
    }

    func testTheEventsComeFirstAndGetEveryCall() async throws {
        let settler = settler(changes: NotedChanges(log: log, clock: clock))
        await settler.begin()
        try await settler.settle(.after(.focus(app: "Notes")))
        await settler.end()
        XCTAssertEqual(log.all.first, "begin settling")
        XCTAssertEqual(log.all.last, "end settling")
        XCTAssertEqual(log.all.count, 4)
        XCTAssertTrue(log.all[1].hasPrefix("settle "))
        XCTAssertTrue(log.all[2].hasPrefix("quiet "))
    }

    func testAClickAndAMenuWaitForAFirstSign() async throws {
        for command in [click, .menu(["File", "Save"])] {
            let log = try await asked(.after(command)).suffix(2)
            XCTAssertEqual(log, ["appearance since 0 until \(ms(WatchTiming.firstSign))", quiet(.after(command))])
        }
    }

    func testOtherStepsOnlyWaitUntilItIsQuiet() async throws {
        let key = try XCTUnwrap(KeyChord(parsing: "cmd+n"))
        let nodes = [ElementID(1), ElementID(2)].map { HandTarget.element($0) }
        for command in [HandCommand.key(key), .drag(from: nodes[0], to: nodes[1]), .scroll(.down), .wait()] {
            let last = try await asked(.after(command)).last
            XCTAssertEqual(last, quiet(.after(command)), "\(command)")
        }
        for command in [HandCommand.open("Notes"), .focus(app: "Notes")] {
            let last = try await asked(.after(command)).last
            XCTAssertEqual(last, quiet(.after(command), until: WatchTiming.longestMotion), "\(command)")
        }
        XCTAssertFalse(log.all.contains { $0.hasPrefix("appearance") })
    }

    func testTypingWaitingForSecondsAndDoneLeaveItToTheEvents() async throws {
        for command in [HandCommand.type(text: "milk"), .wait(seconds: 2), .done("Finished.")] {
            let log = try await asked(.after(command))
            XCTAssertEqual(log, [], "\(command)")
        }
    }

    func testTheEndOfATurnCountsFromTheLastStep() async throws {
        let settler = settler(changes: NotedChanges(log: log, clock: clock))
        await clock.advance(by: .milliseconds(100))
        await settler.begin()
        await clock.advance(by: .milliseconds(300))
        try await settler.settle(.endOfTurn)
        XCTAssertEqual(log.all.last, quiet(.endOfTurn, since: 100), "without a step it counts from the beginning")
        try await settler.settle(.after(.type(text: "milk")))
        await clock.advance(by: .milliseconds(300))
        try await settler.settle(.endOfTurn)
        XCTAssertEqual(log.all.last, quiet(.endOfTurn, since: 400))
    }

    func testBetweenStepsPicturesGetNoMoreThanTheLongestMotionButNeverMoreThanTheLimit() async throws {
        let open = SettleMoment.after(.open("Notes"))
        let slowly = try await asked(open, events: .milliseconds(900)).last
        XCTAssertEqual(slowly, quiet(open, until: .milliseconds(900) + WatchTiming.longestMotion))
        // This one begins 900 ms after the clock's start.
        let late = HandsTiming.settle(open).limit - .milliseconds(100)
        let tooSlowly = try await asked(open, events: late).last
        XCTAssertEqual(tooSlowly, quiet(open, since: 900), "never longer than the hands allow")
    }

    // MARK: - Together with ChangeWatch

    func testAClickThatDoesNothingCostsTheFirstSignAndNoMore() async throws {
        let screen = await watching()
        try await expectAClick(on: screen, toTake: ms(WatchTiming.firstSign)) { _ in nil }
    }

    func testASheetThatSlidesInIsWaitedForAndNotLonger() async throws {
        let screen = await watching()
        try await expectAClick(on: screen, toTake: 367) { time in  // 67 after the last picture that moved
            guard (100...300).contains(time) else { return nil }
            return .speckled().painting(PixelRect(x: 60, y: 0, width: 200, height: time / 3), shade: 250)
        }
    }

    func testAPageThatNeverStopsCostsNoMoreThanTheLimit() async throws {
        let screen = await watching()
        try await expectAClick(on: screen, toTake: ms(HandsTiming.settle(.after(click)).limit)) { .speckled(seed: $0) }
    }

    func testWithoutPicturesItTakesExactlyAsLongAsTheEvents() async throws {
        let feed = FakeFeed(displays: [])
        let changes = ChangeWatch(frames: feed, comparing: PictureDiff(), clock: clock)
        await changes.begin()
        for moment in [SettleMoment.after(click), .after(.wait()), .endOfTurn] {
            let settler = settler(events: .milliseconds(70), changes: changes)
            let begin = clock.now
            try await settle(settler, moment, events: .milliseconds(70))
            XCTAssertEqual(clock.now, begin + .milliseconds(70), "\(moment)")
        }
    }

    // MARK: - Errors

    func testErrorsOfTheEventsGoThroughAndCancellingEndsIt() async throws {
        let failing = LiveSettler(events: FailingEvents(), changes: FakeChanges(), clock: clock)
        do {
            try await failing.settle(.endOfTurn)
            XCTFail("the error got lost")
        } catch {
            XCTAssertEqual(error as? HandsFailure, .notAnswering)
        }
        let screen = await watching()
        let answer = ChangeAnswer(clock) { [click] in try await screen.settler.settle(.after(click)) }
        try await clock.waitForSleepers(1)
        answer.cancel()
        do {
            try await answer.value()
            XCTFail("a cancelled wait has to throw")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }

    // MARK: - Helpers

    private struct Screen: Sendable {
        let feed: FakeFeed
        let changes: ChangeWatch
        let settler: LiveSettler
    }

    /// A page that has stood still for five seconds.
    private func watching() async -> Screen {
        let feed = FakeFeed()
        feed.show(.speckled(), at: clock.now)
        let changes = ChangeWatch(frames: feed, comparing: PictureDiff(), clock: clock)
        await changes.begin()
        await clock.advance(by: .seconds(5))
        return Screen(feed: feed, changes: changes, settler: settler(changes: changes))
    }

    /// Settles after a click, to the millisecond. `showing` says which picture is new so many milliseconds after it, every 20.
    private func expectAClick(
        on screen: Screen, toTake expected: Int, showing: (Int) -> GrayImage?, line: UInt = #line
    ) async throws {
        let begin = clock.now
        let answer = ChangeAnswer(clock) { [click] in try await screen.settler.settle(.after(click)) }
        try await clock.waitForSleepers(1)
        for time in stride(from: 20, to: expected, by: 20) {
            await clock.advance(by: clock.now.duration(to: begin + .milliseconds(time)))
            if let picture = showing(time) { screen.feed.show(picture, at: clock.now) }
            try await screen.changes.waitForQuestions(1, on: clock)
        }
        await clock.advance(by: clock.now.duration(to: begin + .milliseconds(expected - 1)))
        XCTAssertNil(answer.at, "too early", line: line)
        await clock.advance(by: .milliseconds(1))
        try await answer.value()
        XCTAssertEqual(answer.at.map { begin.duration(to: $0) }, .milliseconds(expected), line: line)
    }
}

/// Notes what it is asked, in milliseconds since the clock's start, and never waits.
private struct NotedChanges: ChangeWatching {
    let log: CallLog
    let clock: VirtualClock

    private func time(_ moment: ContinuousClock.Instant) -> Int { Self.milliseconds(clock.start.duration(to: moment)) }

    private static func milliseconds(_ duration: Duration) -> Int { Int((duration / .milliseconds(1)).rounded()) }

    func change(on display: CGDirectDisplayID, since moment: ContinuousClock.Instant) async -> ScreenChange? {
        log.add("change since \(time(moment))")
        return nil
    }

    func quiet(
        for duration: Duration, since moment: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> Bool {
        log.add("quiet for \(Self.milliseconds(duration)) since \(time(moment)) until \(time(end))")
        return true
    }

    func appearance(
        since moment: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> ScreenChange? {
        log.add("appearance since \(time(moment)) until \(time(end))")
        return nil
    }

    func lastChange(since moment: ContinuousClock.Instant) async -> ContinuousClock.Instant? { nil }
}

private struct FailingEvents: ScreenSettling {
    func begin() async {}
    func settle(_ moment: SettleMoment) async throws { throw HandsFailure.notAnswering }
    func end() async {}
}
