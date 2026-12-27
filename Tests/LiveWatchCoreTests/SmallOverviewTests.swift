import CoreGraphics
import ImageIO
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// The small picture of the whole screen that can go along with a part.
final class SmallOverviewTests: XCTestCase {
    private let clock = VirtualClock()
    private let display = LiveDisplay(
        id: 3, pixelWidth: 797, pixelHeight: 518, frame: CGRect(x: -1512, y: -200, width: 1512, height: 982)
    )
    private lazy var feed = FakeFeed(displays: [display])
    private lazy var first = GrayImage.speckled(width: 797, height: 518)

    private func gate() -> SendGate {
        SendGate(frames: feed, comparing: SimpleComparing(), memory: .kept, overview: true, clock: clock) { .zero }
    }

    /// The first picture, then one with a spot that grows a little each time.
    private func look(_ gate: SendGate, spots: Int) async throws -> [HandsPicture] {
        let spot = PixelRect(x: 400, y: 300, width: 9 * spots, height: 20)
        feed.show(first.painting(spot, shade: 0), on: display, at: clock.now)
        return try await gate.pictures(of: nil)
    }

    func testItComesWithAPartAndIsNotNeededWithAWholePicture() async throws {
        let gate = gate()
        let whole = try await look(gate, spots: 0)
        XCTAssertEqual(whole.map(\.label), ["The only screen"])
        let pictures = try await look(gate, spots: 1)
        XCTAssertEqual(pictures.map(\.screen.number), [2, 3])
        XCTAssertEqual(pictures.last?.label, "Screen 3 (s3), all of screen 1 made small, only to show what is where")
        XCTAssertEqual(
            pictures.last?.screen, ScreenFrame(number: 3, pixelWidth: 199, pixelHeight: 130, frame: display.frame)
        )
        let none = try await look(gate, spots: 1)
        XCTAssertTrue(none.isEmpty)
    }

    /// It is too coarse to look for a thing in, and its pixels are not those of `part`.
    func testItIsNothingToTrackByButStillBelongsToItsScreen() async throws {
        let gate = gate()
        for spots in 0...1 { _ = try await look(gate, spots: spots) }
        let known = await gate.picture(number: 3)
        XCTAssertNil(known)
        feed.show(first.painting(PixelRect(x: 100, y: 100, width: 50, height: 50), shade: 0), on: display, at: clock.now)
        let pictures = try await gate.pictures(of: 3)
        XCTAssertEqual(pictures.map(\.screen.number), [4, 5])
    }

    func testAPartNeverGoesWithoutItsOverviewWhenNumbersRunOut() async throws {
        let gate = gate()
        var numbers: [[Int]] = []
        for spots in 0..<14 { numbers.append(try await look(gate, spots: spots).map(\.screen.number)) }
        XCTAssertEqual(numbers.flatMap { $0 }.max(), 15, "sixteen is left over")
        XCTAssertTrue(numbers.allSatisfy { $0 == [1] || $0.count == 2 })
        XCTAssertEqual(Set(numbers.suffix(3)), [[1]])
    }

    /// The JPEG is a real one here: each of its pixels has to show what is at the point it leads to.
    func testEachOfItsPixelsShowsTheSpotItLeadsTo() async throws {
        let gate = gate()
        var pictures: [HandsPicture] = []
        for spots in 0...1 { pictures = try await look(gate, spots: spots) }
        let overview = try XCTUnwrap(pictures.last)
        let small = try decoded(overview.jpeg)
        XCTAssertEqual(small.bounds, PixelRect(x: 0, y: 0, width: 199, height: 130))
        let newest = try XCTUnwrap(feed.newest(of: display.id)).gray
        var error = 0.0
        for y in 0..<small.height {
            for x in 0..<small.width {
                let pixel = PicturePixel(x: Double(x), y: Double(y), screen: 3)
                let point = try XCTUnwrap(overview.screen.point(of: pixel))
                let there = try XCTUnwrap(display.numbered(1).pixel(of: point))
                let around = PixelRect(x: Int(there.x) - 2, y: Int(there.y) - 2, width: 4, height: 4)
                let shades = try XCTUnwrap(newest.cropped(to: around)).bytes
                error += abs(Double(small[x, y]) - Double(shades.map(Int.init).reduce(0, +)) / Double(shades.count))
            }
        }
        error /= Double(small.bounds.area)
        XCTAssertLessThan(error, 25, "of 255, on random blocks, which a JPEG blurs")
        // One pixel to the side is another block, so a shift would show.
        XCTAssertGreaterThan(shiftedError(small, newest), error * 2)
    }

    private func shiftedError(_ small: GrayImage, _ newest: GrayImage) -> Double {
        let inside = PixelRect(x: 0, y: 0, width: small.width - 2, height: small.height - 1)
        let sum = (0..<inside.height).reduce(0.0) { sum, y in
            (0..<inside.width).reduce(sum) { $0 + abs(Double(small[$1, y]) - Double(newest[($1 + 1) * 4 + 2, y * 4 + 2])) }
        }
        return sum / Double(inside.area)
    }

    private func decoded(_ jpeg: Data) throws -> GrayImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        var bytes = [UInt8](repeating: 0, count: image.width * image.height)
        let space = try XCTUnwrap(image.colorSpace)
        XCTAssertEqual(space.model, .monochrome)
        try bytes.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width, space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        return try XCTUnwrap(GrayImage(width: image.width, height: image.height, bytes: bytes))
    }
}
