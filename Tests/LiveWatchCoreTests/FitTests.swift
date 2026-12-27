import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

// Shows that the shared types are enough to build the parts, and that these fit HANDS.md's protocols as they are. The
// sketches are the shortest thing that works, not the parts themselves.

/// WATCH.md section 4.
private struct SketchSettler: ScreenSettling {
    let events: any ScreenSettling
    let changes: any ChangeWatching
    let clock: any WatchClock

    func begin() async { await events.begin() }
    func end() async { await events.end() }

    func settle(_ moment: SettleMoment) async throws {
        let step = clock.now
        try await events.settle(moment)
        if case .after(.type) = moment { return }
        let times = HandsTiming.settle(moment)
        if case .after(.click) = moment {
            _ = try await changes.appearance(since: step, until: step + WatchTiming.firstSign)
        }
        let end = min(step + times.limit, clock.now + WatchTiming.longestMotion)
        _ = try await changes.quiet(for: max(times.quiet, WatchTiming.still), since: step, until: end)
    }
}

/// WATCH.md section 5, with an answer instead of a search.
private struct SketchListing: ElementListing {
    let listing: any ElementListing
    let sent: any SentPictures
    let place: TrackedPlace

    func begin() async { await listing.begin() }
    func read() async throws -> ElementList { try await listing.read() }

    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        guard case let .click(.pixel(pixel), kind) = command, let picture = await sent.picture(number: pixel.screen),
              case let .found(right, down) = place,
              let point = picture.screen.point(of: PicturePixel(
                  x: pixel.x + Double(right), y: pixel.y + Double(down), screen: pixel.screen
              )),
              let now = screens.lazy.compactMap({ $0.pixel(of: point) }).first else {
            return try await listing.aim(command, on: screens)
        }
        return try await listing.aim(.click(.pixel(now), kind), on: screens)
    }
}

/// WATCH.md section 6, for one display and without parts.
private actor SketchGate: PictureTaking, SentPictures {
    private let frames: any LiveFrames
    private let clock: any WatchClock
    private var last: SentPicture?

    init(frames: any LiveFrames, clock: any WatchClock) {
        self.frames = frames
        self.clock = clock
    }

    func picture(number: Int) -> SentPicture? { last.flatMap { $0.screen.number == number ? $0 : nil } }

    func pictures(of screen: Int?) async throws -> [HandsPicture] {
        guard let display = frames.displays.first else { throw LiveFeedError.noSuchDisplay }
        let frame = try await frames.frame(of: display.id, seenAfter: clock.now - WatchTiming.present)
        if let last, SimpleComparing().areas(from: last.gray, to: frame.gray).isEmpty { return [] }
        let screen = display.numbered(1)
        last = SentPicture(screen: screen, display: display.id, part: display.bounds, gray: frame.gray)
        let jpeg = try frame.picture.jpeg(of: display.bounds, pointer: nil)
        return [HandsPicture(jpeg: jpeg, label: "The only screen", screen: screen)]
    }
}

final class FitTests: XCTestCase {
    func testSettlingAsksTheEventsFirstAndKeepsToTheirLimit() async throws {
        let (clock, log) = (VirtualClock(), CallLog())
        let events = FakeEventSettling(log: log, clock: clock, duration: .milliseconds(60))
        let settler: any ScreenSettling = SketchSettler(events: events, changes: FakeChanges(), clock: clock)
        await settler.begin()
        let work = Task { try await settler.settle(.after(.click(.element(ElementID(1))))) }
        try await clock.waitForSleepers(1)
        await clock.advance(by: .milliseconds(60))
        try await work.value
        await settler.end()
        XCTAssertEqual(log.all.first, "begin settling")
        XCTAssertEqual(log.all.count, 3)
        XCTAssertLessThanOrEqual(clock.now, clock.start + HandsTiming.settle(.endOfTurn).limit)
    }

    func testAPixelOfAPartIsClickedWhereItsThingIsNow() async throws {
        let display = LiveDisplay.madeUp(x: 100, y: 50)
        let part = PixelRect(x: 40, y: 60, width: 100, height: 80)
        let gray = try XCTUnwrap(GrayImage.speckled().cropped(to: part))
        let sent = FakeSentPictures([
            SentPicture(screen: display.numbered(2, showing: part), display: display.id, part: part, gray: gray),
        ])
        let listing: any ElementListing = SketchListing(
            listing: FakeListing(log: CallLog()), sent: sent, place: .found(right: 0, down: -30)
        )
        let click = HandCommand.click(.pixel(PicturePixel(x: 10, y: 40, screen: 2)))
        let aim = try await listing.aim(click, on: [display.numbered(1)])
        // Pixel 50, 70 of the whole picture, at 1.5 points each.
        XCTAssertEqual(aim.point, CGPoint(x: 100 + 50.5 * 1.5, y: 50 + 70.5 * 1.5))
    }

    func testPicturesComeFromTheFeedAndOnlyWhenThereIsSomethingNew() async throws {
        let (clock, feed) = (VirtualClock(), FakeFeed())
        let gate = SketchGate(frames: feed, clock: clock)
        let pictures: any PictureTaking = gate
        feed.show(.plain(), at: clock.now)
        let first = try await pictures.pictures(of: nil)
        XCTAssertEqual(first.map { String(decoding: $0.jpeg, as: UTF8.self) }, ["frame 1: 0,0 320x200"])
        let again = try await pictures.pictures(of: 1)
        XCTAssertTrue(again.isEmpty)
        feed.show(.plain(shade: 10), at: clock.now)
        let changed = try await pictures.pictures(of: 1)
        XCTAssertEqual(changed.count, 1)
        let known = await gate.picture(number: 1)
        XCTAssertEqual(known?.gray, .plain(shade: 10))
    }
}
