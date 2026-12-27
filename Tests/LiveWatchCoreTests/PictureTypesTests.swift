import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

final class PictureTypesTests: XCTestCase {
    // MARK: - PixelRect

    func testRectanglesThatOnlyTouchShareNothing() {
        let left = PixelRect(x: 0, y: 0, width: 10, height: 10)
        XCTAssertNil(left.intersection(PixelRect(x: 10, y: 0, width: 5, height: 10)))
        XCTAssertEqual(
            left.intersection(PixelRect(x: 9, y: 8, width: 5, height: 5)), PixelRect(x: 9, y: 8, width: 1, height: 2)
        )
    }

    func testUnionIgnoresEmptyRectangles() {
        let one = PixelRect(x: 5, y: 5, width: 2, height: 2)
        let empty = PixelRect(x: 0, y: 0, width: 0, height: 9)
        XCTAssertEqual(one.union(empty), one)
        XCTAssertEqual(empty.union(one), one)
        XCTAssertEqual(one.union(PixelRect(x: 9, y: 1, width: 1, height: 1)), PixelRect(x: 5, y: 1, width: 5, height: 6))
    }

    func testContainsPixelsUpToButNotIncludingTheFarEdge() {
        let area = PixelRect(x: 2, y: 3, width: 4, height: 5)
        XCTAssertTrue(area.contains(x: 5, y: 7))
        XCTAssertFalse(area.contains(x: 6, y: 7))
        XCTAssertTrue(area.contains(area))
        XCTAssertFalse(area.contains(area.padded(by: 1)))
        XCTAssertFalse(area.contains(PixelRect(x: 3, y: 4, width: 0, height: 0)))
    }

    func testNegativeSizeCountsAsEmpty() {
        XCTAssertTrue(PixelRect(x: 0, y: 0, width: -3, height: 4).isEmpty)
        XCTAssertTrue(PixelRect(x: 0, y: 0, width: 4, height: 4).padded(by: -3).isEmpty)
    }

    // MARK: - GrayImage

    func testImageNeedsOneByteForEachPixel() {
        XCTAssertNil(GrayImage(width: 2, height: 2, bytes: [1, 2, 3]))
        XCTAssertNil(GrayImage(width: 0, height: 0, bytes: []))
        XCTAssertNotNil(GrayImage(width: 2, height: 1, bytes: [1, 2]))
    }

    func testCropIsCutToThePicture() throws {
        let image = try XCTUnwrap(GrayImage(width: 3, height: 2, bytes: [1, 2, 3, 4, 5, 6]))
        XCTAssertEqual(
            image.cropped(to: PixelRect(x: 1, y: 0, width: 9, height: 9)),
            GrayImage(width: 2, height: 2, bytes: [2, 3, 5, 6])
        )
        XCTAssertNil(image.cropped(to: PixelRect(x: 3, y: 0, width: 1, height: 1)))
        XCTAssertEqual(image[2, 1], 6)
    }

    func testPicturesDoNotPrintTheirPixels() {
        let image = GrayImage.plain(width: 3, height: 2, shade: 77)
        XCTAssertEqual("\(image)", "3 x 2 gray")
        XCTAssertEqual(String(reflecting: image), "3 x 2 gray")
        XCTAssertFalse("\(LiveFrame.madeUp(image, at: .now))".contains("77"))
    }

    // MARK: - LiveDisplay

    func testPixelsAndPlacesOfASecondDisplay() {
        let display = LiveDisplay.madeUp(x: -480, y: 90)  // 1.5 points to a pixel
        let area = PixelRect(x: 10, y: 20, width: 30, height: 40)
        XCTAssertEqual(display.place(of: area), CGRect(x: -465, y: 120, width: 45, height: 60))
        XCTAssertEqual(display.pixels(of: display.place(of: area)), area)
        XCTAssertNil(display.pixels(of: CGRect(x: 0, y: 0, width: 50, height: 50)))
    }

    func testPlacesComeBackAsTheSamePixelsAtAnUnevenScale() {
        // A 14-inch MacBook Pro: 1512 x 982 points sent as 1596 x 1036 pixels.
        let display = LiveDisplay(
            id: 1, pixelWidth: 1596, pixelHeight: 1036, frame: CGRect(x: 0, y: 0, width: 1512, height: 982)
        )
        for start in stride(from: 0, to: 1000, by: 7) {
            let area = PixelRect(x: start, y: start, width: 13, height: 29)
            XCTAssertEqual(display.pixels(of: display.place(of: area)), area)
        }
    }

    func testEvenATinyPlaceHasAPixel() {
        let display = LiveDisplay.madeUp()
        XCTAssertEqual(
            display.pixels(of: CGRect(x: 1.5, y: 0, width: 0.0000001, height: 0.0000001)),
            PixelRect(x: 1, y: 0, width: 1, height: 1)
        )
        XCTAssertEqual(display.pixels(of: CGRect(x: 470, y: 290, width: 99, height: 99))?.maxX, 320)
    }

    func testANumberedPartPointsAtTheSamePlaceAsTheWholeScreen() throws {
        let display = LiveDisplay.madeUp(x: 100, y: 50)
        let part = PixelRect(x: 40, y: 60, width: 100, height: 80)
        let whole = display.numbered(1)
        let piece = display.numbered(3, showing: part)
        XCTAssertEqual(piece.pixelWidth, 100)
        let onPart = try XCTUnwrap(piece.point(of: PicturePixel(x: 7, y: 9, screen: 3)))
        let onWhole = try XCTUnwrap(whole.point(of: PicturePixel(x: 47, y: 69, screen: 1)))
        XCTAssertEqual(onPart.x, onWhole.x, accuracy: 0.001)
        XCTAssertEqual(onPart.y, onWhole.y, accuracy: 0.001)
        XCTAssertNil(piece.point(of: PicturePixel(x: 100, y: 9, screen: 3)))
    }

    // MARK: - LiveFrame and ScreenChange

    func testAFrameIsNeverSeenBeforeItWasCaptured() {
        let now = ContinuousClock.now
        let frame = LiveFrame.madeUp(.plain(), at: now, seenAt: now - .seconds(1))
        XCTAssertEqual(frame.seenAt, now)
        let later = frame.seen(at: now + .seconds(2))
        XCTAssertEqual(later.seenAt, now + .seconds(2))
        XCTAssertEqual(later.capturedAt, now)
        XCTAssertEqual(later.seen(at: now).seenAt, now + .seconds(2))
    }

    func testAChangeHasAreas() throws {
        let now = ContinuousClock.now
        XCTAssertNil(ScreenChange(display: 1, areas: [], firstAt: now, lastAt: now))
        let areas = [PixelRect(x: 0, y: 0, width: 5, height: 5), PixelRect(x: 50, y: 40, width: 10, height: 10)]
        let change = try XCTUnwrap(ScreenChange(display: 1, areas: areas, firstAt: now, lastAt: now))
        XCTAssertEqual(change.box, PixelRect(x: 0, y: 0, width: 60, height: 50))
        XCTAssertTrue(change.touches(PixelRect(x: 55, y: 45, width: 1, height: 1)))
        XCTAssertFalse(change.touches(PixelRect(x: 20, y: 20, width: 5, height: 5)), "between the areas nothing changed")
    }
}
