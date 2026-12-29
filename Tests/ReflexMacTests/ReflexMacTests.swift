import CoreGraphics
import CoreText
import CoreVideo
import LiveWatchCore
import WispHandsCore
import XCTest
@testable import ReflexCore
@testable import ReflexMac

/// The parts that know the Mac, with pictures that are drawn here. Nothing is captured.
final class ReflexMacTests: XCTestCase {
    private let area = PixelRect(x: 10, y: 20, width: 64, height: 32)

    private func buffer(_ width: Int, _ height: Int, format: OSType = kCVPixelFormatType_32BGRA) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, format, nil, &buffer)
        let made = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(made, [])
        defer { CVPixelBufferUnlockBaseAddress(made, []) }
        if format == kCVPixelFormatType_32BGRA, let start = CVPixelBufferGetBaseAddress(made) {
            for y in 0..<height {
                let row = (start + y * CVPixelBufferGetBytesPerRow(made)).assumingMemoryBound(to: UInt8.self)
                for x in 0..<width { (row[x * 4], row[x * 4 + 1], row[x * 4 + 2], row[x * 4 + 3]) = (UInt8(x), UInt8(y), 200, 255) }
            }
        }
        return made
    }

    func testAPictureOfTheStreamKeepsItsPlacesAndColors() throws {
        let picture = try XCTUnwrap(ReflexStream.copy(try buffer(64, 32), area, at: 1, serial: 1))
        XCTAssertEqual(picture.color(10, 20), PixelColor(red: 200, green: 0, blue: 0))
        XCTAssertEqual(picture.color(73, 51), PixelColor(red: 200, green: 31, blue: 63))
        XCTAssertNil(ReflexStream.copy(try buffer(60, 32), area, at: 1, serial: 1), "another size")
        XCTAssertNil(ReflexStream.copy(try buffer(64, 32, format: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange), area, at: 1, serial: 1))
    }

    func testWhoeverWaitsGetsTheNextPicture() throws {
        let stream = ReflexStream(area: area), clock = HostClock()
        XCTAssertNil(stream.next(after: 0, until: clock.now() + 0.01))
        let made = try buffer(64, 32), heard = expectation(description: "heard")
        stream.onPicture { picture in
            XCTAssertNil(stream.newest, "whoever listens hears of it first")
            XCTAssertEqual(picture.serial, 1)
            heard.fulfill()
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.03) { stream.take(made, shownAt: mach_absolute_time()) }
        let picture = try XCTUnwrap(stream.next(after: 0, until: clock.now() + 2))
        XCTAssertLessThan(clock.now() - picture.at, 0.05)
        wait(for: [heard], timeout: 1)
        XCTAssertNil(stream.next(after: 1, until: clock.now()))
    }

    func testAsksForThePixelsOfClaudesPictureAndNoPointer() {
        let configuration = ReflexStream.configuration(PixelRect(x: 0, y: 90, width: 1596, height: 900), CGRect(x: 0, y: 85, width: 1512, height: 852))
        XCTAssertEqual([configuration.width, configuration.height], [1596, 900])
        XCTAssertEqual(configuration.sourceRect, CGRect(x: 0, y: 85, width: 1512, height: 852))
        XCTAssertFalse(configuration.showsCursor)
        XCTAssertFalse(configuration.capturesAudio)
    }

    func testTheClockWaitsToTheMoment() {
        let clock = HostClock(), begin = clock.now()
        clock.sleep(until: begin + 0.02)
        XCTAssertGreaterThanOrEqual(clock.now(), begin + 0.02)
        clock.sleep(until: begin)  // long ago
        clock.sleep(until: -.infinity)
    }

    // MARK: - Reading

    /// Forty numbers on tiles, as in the test of the same kind.
    func testReadsFortyNumbersOnTiles() throws {
        let frame = PixelRect(x: 0, y: 0, width: 1000, height: 640)
        let places = (1...40).map { (number: $0, box: PixelRect(x: 20 + ($0 * 7) % 40 % 10 * 96, y: 20 + ($0 * 7) % 40 / 10 * 150, width: 80, height: 80)) }
        let picture = try XCTUnwrap(Self.picture(frame) { context in
            context.setFillColor(red: 0.17, green: 0.53, blue: 0.82, alpha: 1)
            context.fill(CGRect(x: 0, y: 0, width: 1000, height: 640))
            for place in places { Self.draw("\(place.number)", in: place.box, context, 640) }
        })
        let found = PictureReader(VisionReader()).numbers(picture, in: frame)
        XCTAssertEqual(Set(found.compactMap(\.number)), Set(1...40))
        for one in found { XCTAssertTrue(places.contains { $0.number == one.number && $0.box.containsMiddle(of: one.box) }, one.text) }
    }

    private static func draw(_ text: String, in box: PixelRect, _ context: CGContext, _ height: Int) {
        context.setStrokeColor(red: 0.5, green: 0.72, blue: 0.9, alpha: 1)
        context.setLineWidth(4)
        context.stroke(CGRect(x: box.x + 2, y: height - box.maxY + 2, width: box.width - 4, height: box.height - 4))
        let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 50, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
        ]))
        let width = CTLineGetTypographicBounds(line, nil, nil, nil)
        context.textPosition = CGPoint(x: Double(box.midX) - width / 2, y: Double(height - box.midY) - 18)
        CTLineDraw(line, context)
    }

    private static func picture(_ frame: PixelRect, _ draw: (CGContext) -> Void) -> ColorPicture? {
        guard let context = CGContext(
            data: nil, width: frame.width, height: frame.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
        ) else { return nil }
        draw(context)
        return context.makeImage().flatMap { ColorPicture($0, whole: (frame.width, frame.height), frame: frame, at: 0, serial: 1) }
    }

    // MARK: - The page and the list of controls

    private let screen = ScreenFrame(number: 1, pixelWidth: 1600, pixelHeight: 1000, frame: CGRect(x: 0, y: 0, width: 800, height: 500))

    func testWhatAPageNamesIsMeasuredInClaudesPixels() throws {
        let sight = try XCTUnwrap(PageSight("eyes1\t400\t200\t100\t0\t0\tcomplete\t3\t9\t0\t0\t0\t0\npress\t100\t50\t40\t20\t\tp\t1\t7\nfield\t10\t10\t40\t20\t\t\t2\ttext:Name\npress\t9\t9\t40\t20\t\tpd\t3\tOff\n"))
        XCTAssertEqual(WindowWords(screen: screen).words(in: sight, CGRect(x: 0, y: 100, width: 800, height: 400)), [
            SeenWords("7", PixelRect(x: 400, y: 400, width: 160, height: 80), isButton: true),
        ])
    }

    func testTheListOfControlsSaysWhatCanBePressed() {
        let list = ElementList(app: nil, elements: [
            ScreenElement(id: ElementID(1), kind: .button, name: "Skip", frame: CGRect(x: 10, y: 20, width: 30, height: 40)),
            ScreenElement(id: ElementID(2), kind: .field, name: "Name", frame: CGRect(x: 10, y: 20, width: 30, height: 40)),
            ScreenElement(id: ElementID(3), kind: .button, name: "Later", states: [.dimmed], frame: CGRect(x: 10, y: 20, width: 30, height: 40)),
        ])
        XCTAssertEqual(WindowWords(screen: screen).words(in: list), [SeenWords("Skip", PixelRect(x: 20, y: 40, width: 60, height: 80), isButton: true)])
    }
}
