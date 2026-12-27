import Foundation
import LiveWatchCore
import LiveWatchFakes
import XCTest

final class TargetFollowerTests: XCTestCase {
    private let start = ContinuousClock.now
    private let thing = PixelRect(x: 96, y: 80, width: 48, height: 24)

    private func page(scrolledBy rows: Int) -> GrayImage {
        let page = GrayImage.speckled(height: 500)
        return page.cropped(to: PixelRect(x: 0, y: rows, width: 320, height: 200)) ?? page
    }

    /// Shows the pictures one after the other, each only when the place in the one before is known.
    private func follow(_ pictures: [GrayImage]) async -> [TrackedPlace] {
        let feed = FakeFeed()
        let first = feed.show(page(scrolledBy: 0), at: start)
        let seen = SeenPlaces(TargetFollower(frames: feed).follow(thing, from: first))
        await seen.wait(for: 1)
        for (index, picture) in pictures.enumerated() {
            feed.show(picture, at: start)
            await seen.wait(for: index + 2)
        }
        return seen.all
    }

    func testItStaysOnTheThingWhileThePageScrolls() async {
        let places = await follow([10, 35, 70, 20].map(page))
        XCTAssertEqual(places, [0, -10, -35, -70, -20].map { .found(right: 0, down: $0) })
    }

    func testItHidesWhileTheThingIsGoneAndComesBack() async {
        let places = await follow([page(scrolledBy: 120), page(scrolledBy: 30)])
        XCTAssertEqual(places, [.found(right: 0, down: 0), .lost, .found(right: 0, down: -30)])
    }

    /// Small changes from one picture to the next must not add up until it follows something else.
    func testItLooksForTheFirstLook() async {
        let first = page(scrolledBy: 0)
        let half = first.painting(PixelRect(x: 96, y: 80, width: 24, height: 24), shade: 120)
        let all = half.painting(PixelRect(x: 120, y: 80, width: 24, height: 24), shade: 120)
        let places = await follow([half, all.pasting(first, x: 0, y: 0)])
        XCTAssertEqual(places, [.found(right: 0, down: 0), .lost, .found(right: 0, down: 0)])
    }

    func testAPlaceIsSaidOnlyOnceAndTheEndOfTheFeedIsTheEnd() async {
        let feed = FakeFeed()
        let first = feed.show(page(scrolledBy: 0), at: start)
        let places = TargetFollower(frames: feed).follow(thing, from: first)
        feed.show(page(scrolledBy: 0), at: start)
        feed.show(page(scrolledBy: 0).painting(PixelRect(x: 0, y: 180, width: 9, height: 9), shade: 0), at: start)
        feed.unplug(1)
        var seen: [TrackedPlace] = []
        for await place in places { seen.append(place) }
        XCTAssertEqual(seen, [.found(right: 0, down: 0)])
    }

    func testADisplayOfAnotherSizeAndAThingOutsideAreLost() async {
        let feed = FakeFeed()
        let old = LiveFrame.madeUp(.speckled(width: 200, height: 100), on: LiveDisplay(
            id: 1, pixelWidth: 200, pixelHeight: 100, frame: LiveDisplay.madeUp().frame
        ), at: start)
        feed.show(page(scrolledBy: 0), at: start)
        let resized = SeenPlaces(TargetFollower(frames: feed).follow(thing, from: old))
        await resized.wait(for: 1)
        XCTAssertEqual(resized.all, [.lost])
        let frame = feed.show(page(scrolledBy: 0), at: start)
        let outside = PixelRect(x: 900, y: 0, width: 9, height: 9)
        let nowhere = SeenPlaces(TargetFollower(frames: feed).follow(outside, from: frame))
        await nowhere.wait(for: 1)
        XCTAssertEqual(nowhere.all, [.lost])
    }

    func testStoppingToListenStopsTheWork() async {
        let feed = FakeFeed()
        let first = feed.show(page(scrolledBy: 0), at: start)
        let places = TargetFollower(frames: feed).follow(thing, from: first)
        let listening = Task { for await _ in places {} }
        listening.cancel()
        await listening.value
    }
}

/// Collects the places as they come, so that a test can wait for one without waiting forever.
private final class SeenPlaces: @unchecked Sendable {
    private let lock = NSLock()
    private var places: [TrackedPlace] = []
    private var work: Task<Void, Never>?

    init(_ stream: AsyncStream<TrackedPlace>) {
        work = Task { [weak self] in
            for await place in stream { self?.add(place) }
        }
    }

    deinit { work?.cancel() }

    var all: [TrackedPlace] { lock.withLock { places } }

    /// In real time, but at most five seconds.
    func wait(for count: Int) async {
        let giveUp = ContinuousClock.now + .seconds(5)
        while all.count < count, ContinuousClock.now < giveUp { try? await Task.sleep(for: .milliseconds(1)) }
    }

    private func add(_ place: TrackedPlace) {
        lock.withLock { places.append(place) }
    }
}
