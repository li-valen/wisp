import LiveWatchCore
import LiveWatchFakes
import XCTest

final class PictureDiffTests: XCTestCase {
    private let diff = PictureDiff()
    private let white = GrayImage.plain(shade: 255)

    func testEqualPicturesHaveNoAreas() {
        XCTAssertEqual(diff.areas(from: .speckled(), to: .speckled()), [])
    }

    func testAnotherSizeIsNewAllOver() {
        XCTAssertEqual(diff.areas(from: white, to: .plain(width: 90, height: 70)), [area(0, 0, 90, 70)])
    }

    func testNoiseIsNoChangeAndALittleMoreIs() {
        let page = GrayImage.plain(shade: 200)
        for shade in [194, 206] as [UInt8] {
            XCTAssertEqual(diff.areas(from: page, to: .plain(shade: shade)), [], "\(shade)")
        }
        for shade in [193, 207] as [UInt8] {
            XCTAssertEqual(diff.areas(from: page, to: .plain(shade: shade)), [page.bounds], "\(shade)")
        }
    }

    func testTheBoxIsTightWhereverTheChangeIs() {
        let places = [
            area(0, 0, 1, 1), area(319, 199, 1, 1), area(15, 15, 2, 2), area(33, 40, 5, 9), area(0, 90, 320, 1),
            area(317, 0, 3, 200), area(100, 50, 97, 61),
        ]
        for place in places {
            XCTAssertEqual(diff.areas(from: white, to: white.painting(place, shade: 90)), [place], "\(place)")
        }
    }

    func testPicturesThatAreNoMultipleOfATileWork() {
        for (width, height) in [(1, 1), (9, 9), (16, 17), (21, 5), (47, 33)] {
            let old = GrayImage.plain(width: width, height: height)
            let corner = area(width - 1, height - 1, 1, 1)
            XCTAssertEqual(diff.areas(from: old, to: old.painting(corner, shade: 0)), [corner], "\(width) x \(height)")
        }
    }

    func testDistantChangesStayApartAndTheLargestComesFirst() {
        let (small, large) = (area(10, 10, 4, 4), area(200, 120, 40, 30))
        let new = white.painting(small, shade: 0).painting(large, shade: 0)
        XCTAssertEqual(diff.areas(from: white, to: new), [large, small])
    }

    func testAMovedButtonIsNewInBothPlaces() {
        let button = area(40, 40, 32, 16)
        let page = white.pasting(.speckled(width: 32, height: 16), x: 40, y: 40)
        let areas = diff.areas(from: page, to: page.moving(button, right: 150, down: 100, leaving: 255))
        XCTAssertEqual(Set(areas), [button, area(190, 140, 32, 16)])
    }

    /// Every sign on the keyboard in 9 points, as light as gray text gets.
    func testOneSmallLightLetterCounts() throws {
        let page = GrayImage.plain(width: 64, height: 32, shade: 255)
        for letter in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.,:;'|-_!()" {
            let written = try ChangePictures.text(String(letter), size: 9, shade: 0.78, width: 64, height: 32)
            let areas = diff.areas(from: page, to: written)
            XCTAssertEqual(areas.count, 1, "\(letter)")
            XCTAssertLessThan(areas.first?.area ?? 0, 150, "\(letter)")
        }
    }

    func testManyChangesAreJoinedToAFewWithoutLosingAny() {
        let dots = (0..<40).map { area(2 + $0 % 8 * 40, 2 + $0 / 8 * 40, 3, 3) }
        let areas = diff.areas(from: white, to: dots.reduce(white) { $0.painting($1, shade: 0) })
        XCTAssertLessThanOrEqual(areas.count, WatchLimits.areas)
        for dot in dots { XCTAssertTrue(areas.contains { $0.contains(dot) }, "\(dot)") }
        XCTAssertLessThan(areas.map(\.area).reduce(0, +), white.bounds.area / 2, "neighbours are joined, not the far corners")
    }

    /// Against a slow comparison that cannot be wrong: nothing is missed, and every edge touches something that is new.
    func testRandomPicturesAgainstLookingAtEveryPixel() {
        var random = Dice(seed: 7)
        for round in 0..<60 {
            let old = GrayImage.speckled(width: 40 + random.roll(90), height: 20 + random.roll(90), seed: round)
            let new = (0..<random.roll(30)).reduce(old) { picture, _ in
                let spot = area(random.roll(old.width), random.roll(old.height), 1 + random.roll(12), 1 + random.roll(12))
                return picture.painting(spot, shade: UInt8(random.roll(256)))
            }
            let changed = old.bounds.pixels.filter { abs(Int(old[$0.x, $0.y]) - Int(new[$0.x, $0.y])) > 6 }
            let areas = diff.areas(from: old, to: new)
            XCTAssertLessThanOrEqual(areas.count, WatchLimits.areas)
            XCTAssertTrue(changed.allSatisfy { pixel in areas.contains { $0.contains(x: pixel.x, y: pixel.y) } }, "\(round)")
            XCTAssertEqual(areas, areas.sorted { $0.area > $1.area }, "\(round)")
            for found in areas {
                let inside = changed.filter { found.contains(x: $0.x, y: $0.y) }
                let box = inside.reduce(area(0, 0, 0, 0)) { $0.union(area($1.x, $1.y, 1, 1)) }
                XCTAssertEqual(box, found, "\(round)")
            }
        }
    }

    /// WATCH.md promises 2 ms for a whole screen, but only in a release build:
    /// `swift test -c release -Xswiftc -enable-testing`
    func testAWholeScreenIsQuickInARelease() throws {
        #if DEBUG
            throw XCTSkip("only a release build is quick")
        #else
            let old = GrayImage.speckled(width: 1596, height: 1036, seed: 1)
            let new = GrayImage.speckled(width: 1596, height: 1036, seed: 2)
            let times = (0..<50).map { _ in
                ContinuousClock().measure { XCTAssertFalse(diff.areas(from: old, to: new).isEmpty) }
            }
            print("comparing a whole screen in which everything is new: \(times.min() ?? .zero)")
            XCTAssertLessThan(try XCTUnwrap(times.min()), .milliseconds(2))
        #endif
    }
}

private func area(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> PixelRect {
    PixelRect(x: x, y: y, width: width, height: height)
}

/// The same numbers every time.
private struct Dice {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func roll(_ sides: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int(state >> 33) % sides
    }
}

private extension PixelRect {
    var pixels: [(x: Int, y: Int)] {
        (y..<maxY).flatMap { row in (x..<maxX).map { (x: $0, y: row) } }
    }
}
