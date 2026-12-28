import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// Who takes the pictures of a task, and until when: the camera, the live view, the camera again.
@MainActor
final class LiveEyesTests: XCTestCase {
    private let clock = VirtualClock()
    private let display = LiveDisplay.madeUp()
    private let page = GrayImage.speckled()
    private lazy var feed = FakeFeed(displays: [display])
    private lazy var camera = OneCamera(gray: page, screen: display.numbered(1))
    private var troubles: [LiveFeedError] = []

    private func eyes(_ slow: SlowFeed? = nil) -> LiveEyes {
        feed.show(page, on: display, at: clock.now)
        let parts = MadeUpParts.around(slow ?? feed as any LiveFeed, listing: FakeListing(log: CallLog()), log: CallLog(), clock: clock)
        let eyes = LiveEyes(parts: parts, camera: camera) { [display] in [display.numbered(1)] }
        eyes.onTrouble = { [weak self] in self?.troubles.append($0) }
        return eyes
    }

    /// One turn of an answer goes out with these.
    private func send(_ pictures: [HandsPicture], as number: Int = 1, from eyes: LiveEyes) async throws {
        let look = ScreenLook(pictures: pictures, screens: [display.numbered(1)], list: ElementList(app: nil, elements: []))
        _ = try await eyes.parts.brain(NotingBrain()).reply(to: HandsTurn(number: number, request: "Do it", look: look))
    }

    private func until(_ what: String, line: UInt = #line, _ isTrue: () -> Bool) async throws {
        let giveUp = ContinuousClock.now + .seconds(5)
        while !isTrue() {
            guard ContinuousClock.now < giveUp else { return XCTFail("never: \(what)", line: line) }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    private func isLive(_ picture: HandsPicture?) -> Bool { picture.map { $0.label.hasPrefix("The only screen") } ?? false }

    func testTheCameraFirstThenTheLiveViewAndNothingAfterTheEnd() async throws {
        let eyes = eyes()
        let answer = eyes.begin(memory: .forgotten)
        let first = try await eyes.pictures(of: nil)
        XCTAssertFalse(isLive(first.first))
        XCTAssertFalse(eyes.isWatching)
        XCTAssertEqual(feed.holdCount, 0)
        try await send(first, from: eyes)

        eyes.watch()
        eyes.watch()
        let atOnce = try await eyes.pictures(of: 1)
        XCTAssertFalse(isLive(atOnce.first), "nobody waits for it")
        try await until("the first frame is there") { eyes.isLive }
        XCTAssertEqual(feed.holdCount, 1, "once is enough")
        let live = try await eyes.pictures(of: 1)
        XCTAssertTrue(isLive(live.first))
        try await send(live, as: 2, from: eyes)

        eyes.end(answer)
        XCTAssertFalse(eyes.isWatching)
        try await until("it is off") { self.feed.holdCount == 0 }
        let known = await eyes.parts.gate.picture(number: 1)
        XCTAssertNil(known)
        let last = try await eyes.pictures(of: 1)
        XCTAssertFalse(isLive(last.first))
        XCTAssertEqual(troubles, [])
    }

    /// The person has something else in front, so the live view shows that.
    func testAPictureOfOneWindowComesFromTheCameraAndTheNextOneIsWhole() async throws {
        let eyes = eyes()
        try await send(try await eyes.pictures(of: nil), from: eyes)
        eyes.watch()
        try await until("the first frame is there") { eyes.isLive }
        try await send(try await eyes.pictures(of: 1), as: 2, from: eyes)
        let window = try await eyes.pictures(of: 1, only: 77)
        XCTAssertEqual(camera.windows, [77])
        XCTAssertFalse(isLive(window.first))
        try await send(window, as: 3, from: eyes)
        let known = await eyes.parts.gate.picture(number: 1)
        XCTAssertEqual(known?.gray.width, display.pixelWidth, "its pixels are looked up in that picture")
        let next = try await eyes.pictures(of: 1)
        XCTAssertTrue(isLive(next.first))
        XCTAssertEqual(next.map(\.screen), [display.numbered(1)], "all of it")
        XCTAssertTrue(eyes.isWatching)
        eyes.stop()
    }

    /// The person ends the recording in the menu bar while something else is in front of the window, so no live picture is due.
    func testEndingTheRecordingStopsATaskBehindAsWell() async throws {
        let eyes = eyes()
        try await send(try await eyes.pictures(of: nil), from: eyes)
        try await eyes.isStillAllowed()
        eyes.watch()
        try await until("the first frame is there") { eyes.isLive }
        try await eyes.isStillAllowed()
        feed.fail(.endedByUser)
        do {
            try await eyes.isStillAllowed()
            XCTFail("it goes on")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(troubles, [.endedByUser])
    }

    func testATaskThatIsOverBeforeTheFirstFrameNeverGoesLive() async throws {
        let eyes = eyes()
        try await send(try await eyes.pictures(of: nil), from: eyes)
        eyes.watch()
        eyes.stop()
        try await until("it is off") { self.feed.holdCount == 0 }
        try await Task.sleep(for: .milliseconds(30))
        XCTAssertFalse(eyes.isLive || eyes.isWatching)
        XCTAssertEqual(feed.holdCount, 0)
        XCTAssertEqual(troubles, [], "that is no trouble")
    }

    func testTheCameraGoesOnAfterAFailureForTheRestOfTheTask() async throws {
        let eyes = eyes()
        try await send(try await eyes.pictures(of: nil), from: eyes)
        eyes.watch()
        try await until("the first frame is there") { eyes.isLive }
        feed.fail(.failed("no picture"), frames: 1)
        let picture = try await eyes.pictures(of: 1)
        XCTAssertFalse(isLive(picture.first))
        XCTAssertEqual(troubles, [.failed("no picture")])
        try await until("it is off") { self.feed.holdCount == 0 }
        let next = try await eyes.pictures(of: 1)
        XCTAssertFalse(isLive(next.first))
        XCTAssertEqual(troubles.count, 1)
    }

    func testAFeedThatNeverBeginsIsSaidOnceAndTheCameraGoesOn() async throws {
        for reason in [LiveFeedError.notAllowed, .failed("no stream"), .endedByUser] {
            troubles = []
            let eyes = eyes()
            try await send(try await eyes.pictures(of: nil), from: eyes)
            feed.fail(reason)
            eyes.watch()
            try await until("it has given up") { !eyes.isWatching }
            XCTAssertEqual(troubles, [reason])
            let picture = try await eyes.pictures(of: 1)
            XCTAssertFalse(isLive(picture.first))
            feed.fail(nil)
        }
    }

    /// Nothing may look at the screen any more then, not even the camera.
    func testWhoeverEndsTheRecordingEndsTheLook() async throws {
        let eyes = eyes()
        try await send(try await eyes.pictures(of: nil), from: eyes)
        eyes.watch()
        try await until("the first frame is there") { eyes.isLive }
        feed.fail(.endedByUser)
        let before = camera.count
        do {
            _ = try await eyes.pictures(of: 1)
            XCTFail("it was ended")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(camera.count, before)
        XCTAssertEqual(troubles, [.endedByUser])
    }

    /// The switch is turned off while the live view is still waiting for a frame. That look must not end the task.
    func testALookThatIsUnderWayWhenTheLiveViewIsTurnedOffComesFromTheCamera() async throws {
        let eyes = eyes(SlowFeed(feed: feed, clock: clock))
        try await send(try await eyes.pictures(of: nil), from: eyes)
        eyes.watch()
        try await clock.waitForSleepers(1)
        await clock.advance(by: SlowFeed.wait)
        try await until("the first frame is there") { eyes.isLive }
        let look = Task { try await eyes.pictures(of: 1) }
        try await clock.waitForSleepers(1)
        eyes.stop()
        await clock.advance(by: SlowFeed.wait)
        let picture = try await look.value
        XCTAssertEqual(picture.count, 1)
        XCTAssertFalse(isLive(picture.first))
        XCTAssertEqual(troubles, [])
    }

    /// The old task was stopped in the middle of a look, and the new one is acting already.
    func testALateLookOfTheOldTaskDoesNotEndTheViewOfTheNewOne() async throws {
        let eyes = eyes(SlowFeed(feed: feed, clock: clock))
        let old = eyes.begin(memory: .forgotten)
        try await send(try await eyes.pictures(of: nil), from: eyes)
        eyes.watch()
        try await clock.waitForSleepers(1)
        await clock.advance(by: SlowFeed.wait)
        try await until("the first frame is there") { eyes.isLive }
        let look = Task { try await eyes.pictures(of: 1) }
        try await clock.waitForSleepers(1)
        look.cancel()
        eyes.stop()
        _ = eyes.begin(memory: .forgotten)
        try await send(try await eyes.pictures(of: nil), from: eyes)
        eyes.watch()
        eyes.end(old)
        XCTAssertTrue(eyes.isWatching, "that was the old one")
        do {
            _ = try await look.value
            XCTFail("it was cancelled")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertTrue(eyes.isWatching)
        eyes.stop()
        try await until("it is off") { self.feed.holdCount == 0 }
    }
}

/// Has taken one picture, and hands it out again and again.
@MainActor
private final class OneCamera: PictureTaking {
    private let picture: HandsPicture
    private(set) var count = 0
    private(set) var windows: [Int] = []

    init(gray: GrayImage, screen: ScreenFrame) { picture = .fromCamera(gray, of: screen) }

    func pictures(of screen: Int, only window: Int) async throws -> [HandsPicture] {
        windows.append(window)
        return [picture]
    }

    func pictures(of screen: Int?) async throws -> [HandsPicture] {
        count += 1
        return [picture]
    }
}

/// Each frame takes its time on the test's clock.
private struct SlowFeed: LiveFeed {
    static let wait: Duration = .milliseconds(20)
    let feed: FakeFeed
    let clock: VirtualClock

    var displays: [LiveDisplay] { feed.displays }
    func newest(of display: CGDirectDisplayID) -> LiveFrame? { feed.newest(of: display) }
    func arrivals(of display: CGDirectDisplayID) -> AsyncStream<LiveFrame> { feed.arrivals(of: display) }
    func hold() async throws -> FeedHold { try await feed.hold() }
    func allDisplays() throws -> [LiveDisplay] { try feed.allDisplays() }
    func release(_ hold: FeedHold) async { await feed.release(hold) }

    func frame(of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant) async throws -> LiveFrame {
        try await clock.sleep(until: clock.now + Self.wait)
        return try await feed.frame(of: display, seenAfter: moment)
    }
}
