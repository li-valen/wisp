import CoreGraphics
import HeadStartCore
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// Looks that HeadStart takes while the last step still settles, over the pictures of the live screen.
@MainActor
final class HeadStartLookTests: XCTestCase {
    private let clock = VirtualClock()
    private let log = CallLog()
    private let display = SendGateScene.large()
    private let blank = GrayImage.plain(width: 640, height: 400)
    private lazy var feed = FakeFeed(displays: [display])

    private func parts(reports: Bool) -> LiveParts {
        let events = ReportingEvents(clock: clock, reports: reports)
        let tools = HandsTools(
            listing: PreviewListing(log: log), hands: IdleHands(), settling: events, watcher: IdleWatcher(), poster: IdlePoster()
        )
        return LiveParts(feed: PatientFeed(feed: feed, clock: clock), tools: tools, oldest: .zero, clock: clock) { .zero }
    }

    private func overlap(_ live: LiveParts) -> TurnOverlap<ScreenLook> {
        let time = LookClock(clock)
        let (tools, gate, screens) = (live.tools, live.gate, [display.numbered(1)])
        return TurnOverlap(
            isOn: true, clock: time, settle: { try await tools.settling.settle(.endOfTurn) },
            lastChange: { await tools.settling.lastChange().map(time.moment) },
            look: {
                let list = try await tools.listing.preview(isNew: false)
                return ScreenLook(pictures: try await gate.pictures(of: 1), screens: screens, list: list)
            },
            adopt: { await tools.listing.adopt($0.list) }, openConnection: {}
        )
    }

    /// One step that shows something at once, perhaps something else that many milliseconds later, and the look after it.
    /// Returns what Claude is sent.
    private func turn(changingAgainAt late: Int?, reports: Bool) async throws -> [HandsPicture] {
        let live = parts(reports: reports)
        feed.show(blank, on: display, at: clock.now)
        let question = live.question()
        await question.open(with: try await question.look(seenAfter: clock.now, pointer: .zero), memory: .kept)
        _ = await live.gate.send([])
        await live.tools.settling.begin()
        let overlap = overlap(live)
        overlap.stepBegins()
        overlap.replyEnded()
        let settling = ChangeAnswer(clock) { try await live.tools.settling.settle(.after(.scroll(.down))) }
        try await clock.waitForSleepers(1)
        await clock.advance(by: .milliseconds(10))
        show(at: 10)
        await clock.advance(by: .milliseconds(80))
        try await settling.value()
        feed.stayStill(until: clock.now)
        let begin = clock.now
        overlap.stepLanded(isLast: true)
        let next = Task { try await overlap.nextLook() }
        var isDone = false
        let waiting = Task { _ = await next.result; isDone = true }
        while !isDone, clock.now < begin + .seconds(5) {
            await clock.advance(by: .milliseconds(20))
            let time = Int(begin.duration(to: clock.now) / .milliseconds(1))
            if time == late { show(at: time) } else { feed.stayStill(until: clock.now) }
        }
        guard isDone else {
            next.cancel()
            throw Stuck(log: log.all)
        }
        await waiting.value
        let look = try await next.value
        let sent = await live.gate.send(look.pictures)
        XCTAssertEqual(sent.map(frame), [feed.lastSerial], "Claude gets the last picture")
        await question.end()
        return sent
    }

    private func show(at time: Int) {
        let dot = PixelRect(x: time, y: 200, width: 30, height: 30)
        feed.show(blank.painting(dot, shade: 0), on: display, at: clock.now)
    }

    private func frame(_ picture: HandsPicture?) -> Int? { picture.flatMap { SendGateScene.DrawnPart($0) }?.serial }

    /// The app reports the click and then falls silent, while the page goes on. By the reports alone the first look would do.
    func testAnEarlyLookIsThrownAwayWhenOnlyThePicturesShowThatItIsOld() async throws {
        let sent = try await turn(changingAgainAt: 40, reports: true)
        XCTAssertEqual(sent.map(\.screen.number), [3], "the look that was thrown away had taken number 2")
        XCTAssertEqual(log.all, ["preview", "preview", "adopt"])
    }

    func testAnEarlyLookCountsWhenNothingHasChangedSince() async throws {
        let sent = try await turn(changingAgainAt: nil, reports: false)
        XCTAssertEqual(sent.map(\.screen.number), [2])
        XCTAssertEqual(log.all, ["preview", "adopt"])
    }

    func testAListThatWasOnlyPreviewedDoesNotCount() async throws {
        let live = parts(reports: false)
        _ = try await live.tools.listing.preview(isNew: true)
        XCTAssertEqual(log.all, ["preview new"], "neither read nor adopted")
    }

    /// Without this, HeadStart would not trust any early look in an app that cannot be heard.
    func testThePicturesSpeakForAnAppThatReportsNothing() async throws {
        let live = parts(reports: false)
        feed.show(blank, on: display, at: clock.now)
        let question = live.question()
        _ = try await question.look(seenAfter: clock.now, pointer: .zero)
        await live.tools.settling.begin()
        let none = await live.tools.settling.lastChange()
        XCTAssertNil(none)
        await clock.advance(by: .milliseconds(40))
        feed.show(.plain(width: 640, height: 400, shade: 3), on: display, at: clock.now)
        let changed = clock.now
        await clock.advance(by: .milliseconds(200))
        let last = await live.tools.settling.lastChange()
        XCTAssertEqual(last, changed)
        await question.end()
    }

    /// The report of an app that can be heard counts, also when it is newer than every picture.
    func testAReportThatIsNewerThanThePicturesCounts() async throws {
        let live = parts(reports: true)
        feed.show(blank, on: display, at: clock.now)
        let question = live.question()
        _ = try await question.look(seenAfter: clock.now, pointer: .zero)
        await live.tools.settling.begin()
        await clock.advance(by: .milliseconds(40))
        feed.show(.plain(width: 640, height: 400, shade: 3), on: display, at: clock.now)
        await clock.advance(by: .milliseconds(100))
        try await live.tools.settling.settle(.after(.done("Over.")))
        let reported = clock.now
        await clock.advance(by: .milliseconds(1))
        let last = await live.tools.settling.lastChange()
        XCTAssertEqual(last, reported)
        await question.end()
    }
}

private struct Stuck: Error {
    let log: [String]
}

/// Waits for a frame that is new enough, as the real feed does.
private struct PatientFeed: LiveFeed {
    let feed: FakeFeed
    let clock: VirtualClock

    var displays: [LiveDisplay] { feed.displays }
    func newest(of display: CGDirectDisplayID) -> LiveFrame? { feed.newest(of: display) }
    func arrivals(of display: CGDirectDisplayID) -> AsyncStream<LiveFrame> { feed.arrivals(of: display) }
    func hold() async throws -> FeedHold { try await feed.hold() }
    func allDisplays() throws -> [LiveDisplay] { try feed.allDisplays() }
    func release(_ hold: FeedHold) async { await feed.release(hold) }

    func frame(of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant) async throws -> LiveFrame {
        while (feed.newest(of: display)?.seenAt ?? .distantPast) < moment {
            try await clock.sleep(until: clock.now + .milliseconds(5))
        }
        return try await feed.frame(of: display, seenAfter: moment)
    }
}

private extension ContinuousClock.Instant {
    static var distantPast: ContinuousClock.Instant { .now - .seconds(1_000_000) }
}

/// HeadStart's clock over the one of these tests.
@MainActor
private final class LookClock: HeadStartClock {
    private let clock: VirtualClock

    init(_ clock: VirtualClock) { self.clock = clock }

    var now: Moment { moment(of: clock.now) }
    func moment(of instant: ContinuousClock.Instant) -> Moment { clock.start.duration(to: instant) }
    func sleep(until moment: Moment) async throws { try await clock.sleep(until: clock.start + moment) }
}

private struct PreviewListing: ElementListing {
    let log: CallLog
    private let list = ElementList(app: nil, elements: [])

    func begin() async {}
    func read() async throws -> ElementList {
        log.add("read")
        return list
    }
    func preview(isNew: Bool) async throws -> ElementList {
        log.add(isNew ? "preview new" : "preview")
        return list
    }
    func adopt(_ list: ElementList) async { log.add("adopt") }
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim { Aim() }
}

/// An app that reports each step at once, or one that cannot be heard, and is quiet for 60 ms before it counts as settled.
private actor ReportingEvents: ScreenSettling {
    private let clock: VirtualClock
    private let reports: Bool
    private var last: ContinuousClock.Instant?

    init(clock: VirtualClock, reports: Bool) { (self.clock, self.reports) = (clock, reports) }

    func begin() {}
    func end() {}
    /// "Now" about an app that cannot be heard, as the hands say it.
    func lastChange() -> ContinuousClock.Instant? { reports ? last : clock.now }
    func settle(_ moment: SettleMoment) async throws {
        guard moment == .endOfTurn else { return last = clock.now }
        try await clock.sleep(until: clock.now + .milliseconds(60))
    }
}

private struct IdleHands: HandsActing {
    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect { .done }
}

private struct IdlePoster: EventPosting {
    func post(_ event: InputEvent) throws {}
}

@MainActor
private final class IdleWatcher: StopWatching {
    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) {}
    func stop() {}
}
