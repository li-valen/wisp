import CoreGraphics
import CoreText
import CoreVideo
import Foundation
import ImageIO
@testable import LiveWatch
@testable import LiveWatchCore
import LiveWatchFakes
import XCTest

/// Claude's first pictures are JPEGs of the camera, with the mouse pointer in them. What they show has to be found again in the frames of
/// the live view, which come from another call to macOS and have neither.
final class CameraPictureTests: XCTestCase {
    private struct Style {
        let ink: (Double, Double, Double)
        let paper: (Double, Double, Double)
        let size: Double
    }

    private static let (width, height) = (800, 520)
    private static let styles = [
        Style(ink: (0.05, 0.05, 0.05), paper: (1, 1, 1), size: 11), Style(ink: (0.62, 0.62, 0.62), paper: (1, 1, 1), size: 10),
        Style(ink: (0.1, 0.3, 0.9), paper: (0.95, 0.95, 0.97), size: 12), Style(ink: (0.9, 0.9, 0.9), paper: (0.12, 0.14, 0.2), size: 11),
        Style(ink: (0.8, 0.15, 0.1), paper: (1, 0.97, 0.9), size: 9),
    ]
    private static let words = [
        "Archive", "Reply to Anna", "Invoice 1041", "Lunch on Monday", "Report number 7", "Trip to Rome", "Delete", "New bicycle",
        "Settings", "Tickets", "Dentist at nine", "Rent for May",
    ]

    /// Lines of small letters in several colors, moved up by so many rows. `renamed` is a line that says something else.
    private func page(scrolledBy rows: Int = 0, renamed: Int? = nil) throws -> CGImage {
        let page = try XCTUnwrap(CGContext(
            data: nil, width: Self.width, height: Self.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
        ))
        for (index, style) in Self.styles.enumerated() {
            let column = CGRect(x: index * 160, y: 0, width: 160, height: Self.height)
            page.setFillColor(CGColor(srgbRed: style.paper.0, green: style.paper.1, blue: style.paper.2, alpha: 1))
            page.fill(column)
            for line in 0..<60 {
                let text = line == renamed ? "Something else" : "\(Self.words[(line * 5 + index) % Self.words.count]) \(line)"
                let attributes = [
                    kCTFontAttributeName: CTFontCreateWithName("Helvetica" as CFString, style.size, nil),
                    kCTForegroundColorAttributeName: CGColor(srgbRed: style.ink.0, green: style.ink.1, blue: style.ink.2, alpha: 1),
                ] as CFDictionary
                let written = try XCTUnwrap(CFAttributedStringCreate(nil, text as CFString, attributes))
                page.textPosition = CGPoint(x: column.minX + 10, y: Double(Self.height - 20 - line * 22 + rows))
                CTLineDraw(CTLineCreateWithAttributedString(written), page)
            }
        }
        return try XCTUnwrap(page.makeImage())
    }

    /// As Wisp's camera encodes it, with an arrow at that place.
    private func jpeg(_ image: CGImage, pointer: CGPoint? = nil) throws -> Data {
        let page = try XCTUnwrap(CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
        ))
        page.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        if let pointer { page.fill(CGRect(x: pointer.x, y: Double(image.height) - pointer.y - 20, width: 12, height: 20)) }
        let data = NSMutableData()
        let target = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(target, try XCTUnwrap(page.makeImage()), [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(target))
        return data as Data
    }

    /// The same page as a frame of the live view.
    private func live(_ image: CGImage) throws -> GrayImage {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA, [
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferCGBitmapContextCompatibilityKey: true,
        ] as CFDictionary, &buffer)
        let colors = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(colors, [])
        let page = try XCTUnwrap(CGContext(
            data: CVPixelBufferGetBaseAddress(colors), width: image.width, height: image.height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(colors), space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ))
        page.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        CVPixelBufferUnlockBaseAddress(colors, [])
        return try BufferPicture.converting(colors).gray
    }

    /// Line number `line` of a column, as large as its letters.
    private func place(_ line: Int, in column: Int) -> PixelRect { PixelRect(x: column * 160 + 8, y: 9 + line * 22, width: 100, height: 14) }

    private func given(_ image: CGImage, pointer: CGPoint? = nil) throws -> SentPicture {
        let gray = try XCTUnwrap(GrayImage(jpeg: jpeg(image, pointer: pointer)))
        return SentPicture(screen: display.numbered(1), display: display.id, part: gray.bounds, gray: gray)
    }

    private let display = LiveDisplay(
        id: 1, pixelWidth: width, pixelHeight: height, frame: CGRect(x: 0, y: 0, width: Double(width) * 1.5, height: Double(height) * 1.5)
    )

    private func now(_ image: CGImage) throws -> LiveFrame { LiveFrame.madeUp(try live(image), on: display, at: .now) }

    // MARK: - Shades

    func testAJPEGHasTheShadesOfTheLiveView() throws {
        let image = try page()
        let (now, given) = (try live(image), try XCTUnwrap(GrayImage(jpeg: jpeg(image))))
        XCTAssertEqual(given.bounds, now.bounds)
        let difference = zip(now.bytes, given.bytes).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        XCTAssertLessThan(Double(difference) / Double(now.bytes.count), 2, "of 255, on average")
        XCTAssertNil(GrayImage(jpeg: Data("no picture".utf8)))
        XCTAssertNil(GrayImage(jpeg: Data()))
    }

    // MARK: - Finding things again

    /// What Claude points at in the camera's picture, in every color, before and after the page has scrolled.
    func testLettersAreFoundAgainInTheLiveView() throws {
        let given = try given(page())
        for rows in [0, 36, 101] {
            let now = try live(page(scrolledBy: rows))
            for column in 0..<Self.styles.count {
                let place = PatchFinder.find(place(12, in: column), of: given.gray, in: now)
                XCTAssertEqual(place, .found(right: 0, down: -rows), "column \(column), scrolled by \(rows)")
            }
        }
    }

    /// The arrow is in the camera's picture and in no frame. What lies under it is not known then, and it is never found elsewhere.
    func testWhatThePointerCoveredIsLost() throws {
        let covered = place(12, in: 0)
        let given = try given(page(), pointer: CGPoint(x: covered.x + 30, y: covered.y))
        XCTAssertEqual(PatchFinder.find(covered, of: given.gray, in: try live(page(scrolledBy: 36))), .lost)
        XCTAssertEqual(PatchFinder.find(place(18, in: 0), of: given.gray, in: try live(page(scrolledBy: 36))), .found(right: 0, down: -36))
    }

    // MARK: - What still looks the same

    func testAScreenThatHasNotChangedIsKnownFromTheCamera() throws {
        let arrow = CGPoint(x: 330, y: 300)
        let glance = try XCTUnwrap(ScreenGlance(given: given(page(), pointer: arrow), now: now(page())))
        for column in 0..<Self.styles.count { XCTAssertTrue(glance.isSure(of: place(3, in: column)), "column \(column)") }
        XCTAssertFalse(glance.isSure(of: place(13, in: 2)), "the pointer was there")
    }

    /// One line in small gray letters says something else than in the camera's picture.
    func testALineThatHasChangedSinceTheCameraIsNotKnown() throws {
        let glance = try XCTUnwrap(ScreenGlance(given: given(page()), now: now(page(renamed: 8))))
        for column in 0..<Self.styles.count { XCTAssertFalse(glance.isSure(of: place(8, in: column)), "column \(column)") }
        XCTAssertTrue(glance.isSure(of: place(20, in: 1)))
    }

    func testAnotherDisplayTellsNothing() throws {
        let other = LiveDisplay.madeUp(id: 1)
        XCTAssertNil(ScreenGlance(given: try given(page()), now: .madeUp(.speckled(), on: other, at: .now)))
        let second = LiveDisplay(id: 2, pixelWidth: Self.width, pixelHeight: Self.height, frame: display.frame)
        XCTAssertNil(ScreenGlance(given: try given(page()), now: .madeUp(try live(page()), on: second, at: .now)))
    }
}
