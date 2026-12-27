import LiveWatchCore
import LiveWatchFakes
import XCTest

final class FakesTests: XCTestCase {
    private let start = ContinuousClock.now

    func testReadersGetTheNewestFrameFirstAndThenEveryNewOne() async throws {
        let feed = FakeFeed()
        feed.show(.plain(shade: 1), at: start)
        feed.show(.plain(shade: 2), at: start + .milliseconds(33))
        let arrivals = feed.arrivals(of: 1)
        feed.stayStill(until: start + .milliseconds(66))
        feed.show(.plain(shade: 3), at: start + .milliseconds(99))
        feed.unplug(1)
        var shades: [UInt8] = []
        for await frame in arrivals { shades.append(frame.gray[0, 0]) }
        XCTAssertEqual(shades, [2, 3], "staying the same is not a new picture")
        XCTAssertNil(feed.newest(of: 1))
    }

    func testAFrameIsAsNewAsItWasLastSeen() async throws {
        let feed = FakeFeed()
        let shown = feed.show(.plain(), at: start)
        let later = start + .milliseconds(500)
        do {
            _ = try await feed.frame(of: 1, seenAfter: later)
            XCTFail("nothing that new was shown")
        } catch {
            XCTAssertTrue(error is LiveFeedError)
        }
        feed.stayStill(until: later)
        let frame = try await feed.frame(of: 1, seenAfter: later)
        XCTAssertEqual(frame.serial, shown.serial)
        XCTAssertEqual(frame.capturedAt, start)
    }

    func testTheFeedStaysOnUntilTheLastHoldIsReleased() async throws {
        let feed = FakeFeed()
        let old = try await feed.hold()
        let new = try await feed.hold()
        await feed.release(old)
        await feed.release(old)
        XCTAssertEqual(feed.holdCount, 1)
        XCTAssertFalse(feed.displays.isEmpty)
        await feed.release(new)
        XCTAssertTrue(feed.displays.isEmpty)
    }

    func testAMovedElementLeavesItsPlace() {
        let button = PixelRect(x: 40, y: 40, width: 32, height: 16)
        let before = GrayImage.speckled()
        let after = before.moving(button, right: 100, down: 60)
        XCTAssertEqual(after.cropped(to: PixelRect(x: 140, y: 100, width: 32, height: 16)), before.cropped(to: button))
        XCTAssertEqual(after[41, 41], 230)
        let areas = SimpleComparing().areas(from: before, to: after)
        XCTAssertEqual(areas.count, 1)
        XCTAssertEqual(areas.first?.contains(PixelRect(x: 141, y: 101, width: 30, height: 14)), true)
    }

    func testSimpleComparingSeesOneChangedPixelButNoNoise() {
        let old = GrayImage.plain(width: 20, height: 10)
        let letter = PixelRect(x: 7, y: 3, width: 1, height: 1)
        XCTAssertEqual(SimpleComparing().areas(from: old, to: old.painting(letter, shade: 100)), [letter])
        XCTAssertEqual(SimpleComparing().areas(from: old, to: old.painting(letter, shade: 226)), [])
        XCTAssertEqual(
            SimpleComparing().areas(from: old, to: .plain(width: 9, height: 9)),
            [PixelRect(x: 0, y: 0, width: 9, height: 9)]
        )
    }

    func testSpecklesLookDifferentEverywhere() {
        let image = GrayImage.speckled()
        let corners = stride(from: 0, to: 300, by: 20).flatMap { x in stride(from: 0, to: 180, by: 20).map { (x, $0) } }
        let patches = corners.compactMap { image.cropped(to: PixelRect(x: $0.0, y: $0.1, width: 16, height: 16)) }
        XCTAssertEqual(Set(patches.map(\.bytes)).count, corners.count)
    }
}
