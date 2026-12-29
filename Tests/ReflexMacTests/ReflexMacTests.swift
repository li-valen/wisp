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

    /// A disc with rings and a cross in thin lines. Wherever it jumps to, its lines fall on the pixels in another way.
    private static func target(_ x: Double, _ y: Double, _ context: CGContext) {
        context.setFillColor(red: 0.58, green: 0.765, blue: 0.91, alpha: 1)
        context.fillEllipse(in: CGRect(x: x - 44, y: y - 44, width: 88, height: 88))
        context.setStrokeColor(gray: 1, alpha: 1)
        context.setLineWidth(1.8)
        for radius in [43.0, 29, 14] { context.strokeEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)) }
        context.strokeLineSegments(between: [CGPoint(x: x - 43, y: y), CGPoint(x: x + 43, y: y), CGPoint(x: x, y: y - 43), CGPoint(x: x, y: y + 43)])
    }

    /// Whatever somebody may be asked to click again and again. Each is about 80 pixels wide around its middle.
    private static let things: [(name: String, draw: (Double, Double, CGContext) -> Void)] = [
        ("target", target),
        ("badge of two colors", { x, y, context in
            context.setFillColor(red: 0.95, green: 0.75, blue: 0.1, alpha: 1)
            context.fill(CGRect(x: x - 40, y: y - 40, width: 80, height: 40))
            context.setFillColor(red: 0.75, green: 0.1, blue: 0.2, alpha: 1)
            context.fill(CGRect(x: x - 40, y: y, width: 80, height: 40))
        }),
        ("ball with a shade", { x, y, context in
            for step in 0..<40 {
                let part = Double(step) / 40
                context.setFillColor(red: 0.35 + part * 0.6, green: 0.1 + part * 0.7, blue: 0.1 + part * 0.6, alpha: 1)
                context.fillEllipse(in: CGRect(x: x - 40 + part * 30, y: y - 40 + part * 30, width: 80 - part * 70, height: 80 - part * 70))
            }
        }),
        ("star", { x, y, context in
            context.setFillColor(red: 1, green: 0.85, blue: 0.2, alpha: 1)
            for corner in 0..<10 {
                let far = corner % 2 == 0 ? 42.0 : 17, turn = Double(corner) * .pi / 5, place = CGPoint(x: x + far * sin(turn), y: y + far * cos(turn))
                if corner == 0 { context.move(to: place) } else { context.addLine(to: place) }
            }
            context.fillPath()
        }),
        ("face", { x, y, context in
            context.setFillColor(red: 0.98, green: 0.8, blue: 0.3, alpha: 1)
            context.fillEllipse(in: CGRect(x: x - 40, y: y - 40, width: 80, height: 80))
            context.setFillColor(gray: 0.1, alpha: 1)
            for eye in [-16.0, 16] { context.fillEllipse(in: CGRect(x: x + eye - 6, y: y + 6, width: 12, height: 14)) }
            context.fill(CGRect(x: x - 18, y: y - 20, width: 36, height: 7))
        }),
        ("ring", { x, y, context in
            context.setStrokeColor(red: 0.9, green: 0.2, blue: 0.3, alpha: 1)
            context.setLineWidth(7)
            context.strokeEllipse(in: CGRect(x: x - 36, y: y - 36, width: 72, height: 72))
        }),
    ]

    /// Nothing here knows of any game: whatever it is, and wherever in it Claude has pointed, the next one like it is found, and only that.
    func testAnyThingIsFoundAgainWhereverItWasPointedAt() throws {
        let frame = PixelRect(x: 0, y: 0, width: 900, height: 500), grounds = [(0.17, 0.53, 0.82), (0.97, 0.97, 0.98), (0.08, 0.08, 0.1)]
        for (red, green, blue) in grounds {
            for thing in Self.things {
                func page(_ x: Double, _ y: Double) throws -> ColorPicture {
                    try XCTUnwrap(Self.picture(frame) { context in
                        context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
                        context.fill(CGRect(x: 0, y: 0, width: 900, height: 500))
                        thing.draw(x, y, context)
                    })
                }
                let first = try page(450, 250), next = try page(203.4, 131.7)
                for (across, down) in [(0, 0), (0, -33), (17, 9), (-12, 15), (8, -5)] {
                    // A program that is given a place beside the thing is told so, and that is another test.
                    guard first.color(450 + across, 250 + down).distance(to: first.color(5, 5)) > 60,
                          let look = LookFinder.sample(first, 450 + across, 250 + down, in: frame) else { continue }
                    let found = LookFinder.things(next, look, in: frame), message = "\(thing.name) at \(across),\(down) on \(red)"
                    XCTAssertFalse(found.isEmpty, message)
                    for box in found.prefix(1) { XCTAssertLessThan(max(abs(Double(box.midX) - 203.4), abs(Double(box.midY) - 368.3)), 32, message) }
                }
            }
        }
    }

    func testATargetOfThinLinesIsFoundWhereverItJumpsTo() throws {
        let frame = PixelRect(x: 0, y: 0, width: 900, height: 500)
        func page(_ x: Double, _ y: Double) throws -> ColorPicture {
            try XCTUnwrap(Self.picture(frame) { context in
                context.setFillColor(red: 0.17, green: 0.53, blue: 0.82, alpha: 1)
                context.fill(CGRect(x: 0, y: 0, width: 900, height: 500))
                Self.target(x, y, context)
                Self.draw("30", in: PixelRect(x: 420, y: 10, width: 60, height: 50), context, 500)
            })
        }
        let first = try page(450, 250), places = [(200.4, 120.6), (703.5, 310.3), (311.7, 402.5), (120.2, 77.9), (640.05, 150.55)]
        // The middle, where the lines cross, one of the lines, a field between them, and the smallest one.
        for (x, y) in [(450, 250), (450, 222), (475, 233), (456, 244)] {
            let look = try XCTUnwrap(LookFinder.sample(first, x, y, in: frame), "\(x),\(y)")
            for (left, bottom) in places {
                let found = LookFinder.things(try page(left, bottom), look, in: frame)
                XCTAssertEqual(found.count, 1, "from \(x),\(y) at \(left),\(bottom)")
                guard let box = found.first else { continue }
                XCTAssertLessThan(abs(Double(box.midX) - left) + abs(Double(box.midY) - (500 - bottom)), 5)
            }
        }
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
