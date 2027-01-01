import CoreGraphics
import ImageIO
import XCTest
@testable import Wisp

/// Made-up pictures only.
final class ShotPictureTests: XCTestCase {
    static func picture(_ width: Int, _ height: Int, draw: (CGContext) -> Void = { _ in }) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        draw(context)
        return context.makeImage()!
    }

    /// From the top left corner.
    private func color(_ image: CGImage, _ x: Int, _ y: Int) -> [UInt8] {
        let pixel = image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!
        let context = CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return Array(UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: 4))
    }

    func testMarginsGrowWithTheWindowBetweenTwoBounds() {
        XCTAssertEqual(ShotPicture.margin(for: CGSize(width: 100, height: 60)), 24)
        XCTAssertEqual(ShotPicture.margin(for: CGSize(width: 400, height: 300)), 36, accuracy: 0.01)
        XCTAssertEqual(ShotPicture.margin(for: CGSize(width: 3000, height: 2000)), 56)
    }

    func testAFrameHasEvenMarginsAtBothScales() throws {
        for (scale, edge) in [(1, 36), (2, 72)] {
            let window = Self.picture(400 * scale, 300 * scale)
            let framed = try XCTUnwrap(ShotPicture.framed(window, scale: CGFloat(scale)))
            XCTAssertEqual([framed.width, framed.height], [400 * scale + 2 * edge, 300 * scale + 2 * edge])
        }
    }

    func testTinyAndHugeWindows() throws {
        let tiny = try XCTUnwrap(ShotPicture.framed(Self.picture(1, 1), scale: 2))
        XCTAssertEqual([tiny.width, tiny.height], [97, 97])
        let huge = try XCTUnwrap(ShotPicture.framed(Self.picture(6000, 3400), scale: 2))
        XCTAssertEqual([huge.width, huge.height], [6224, 3624])
    }

    func testCornersAreRoundOnCreamWithAShadowBelow() throws {
        let black = Self.picture(400, 300) { context in
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        }
        let framed = try XCTUnwrap(ShotPicture.framed(black, scale: 1))
        XCTAssertEqual(color(framed, 36 + 200, 36 + 150), [0, 0, 0, 255])
        XCTAssertGreaterThan(color(framed, 36, 36)[0], 100, "The corner shows the ground")
        let (far, below, above) = (color(framed, 1, 1), color(framed, 236, 340), color(framed, 236, 32))
        XCTAssertEqual(far[3], 255)
        XCTAssertGreaterThan(far[0], 230)
        XCTAssertLessThan(below[0], far[0])
        XCTAssertLessThan(below[0], above[0], "It falls downwards")
    }

    /// A dark box from 40 to 60 each way, with white around it.
    private var boxed: CGImage {
        Self.picture(100, 100) { context in
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 40, y: 40, width: 20, height: 20))
        }
    }

    func testAnEdgeThroughSomethingMovesOutToACleanLine() {
        let area = CGRect(x: 45, y: 45, width: 10, height: 10)
        XCTAssertEqual(ShotPicture.widened(area, in: boxed, by: 12), CGRect(x: 45, y: 45, width: 10, height: 10), "A plain inside is clean already")
        let across = CGRect(x: 30, y: 45, width: 20, height: 10)
        XCTAssertEqual(ShotPicture.widened(across, in: boxed, by: 12), CGRect(x: 30, y: 39, width: 31, height: 22))
        XCTAssertEqual(ShotPicture.widened(across, in: boxed, by: 3), across, "No clean line near enough")
    }

    func testAPartIsCutAtTheScaleOfTheDisplay() throws {
        let display = CGRect(x: 100, y: 0, width: 50, height: 50)
        let part = try XCTUnwrap(ShotPicture.part(CGRect(x: 105, y: 35, width: 10, height: 10), of: boxed, showing: display, scale: 2))
        XCTAssertEqual([part.width, part.height], [20, 20])
        XCTAssertNil(ShotPicture.part(CGRect(x: 0, y: 0, width: 10, height: 10), of: boxed, showing: display, scale: 2))
    }

    func testThePNGKeepsEveryPixelAndSaysItsResolution() throws {
        let data = try XCTUnwrap(ShotPicture.png(Self.picture(30, 20), scale: 2))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 30)
        XCTAssertEqual(properties[kCGImagePropertyDPIWidth] as? Double ?? 0, 144, accuracy: 0.5)
    }

    /// Only when asked for: a framed window to look at.
    func testAnExampleToLookAt() throws {
        guard let path = ProcessInfo.processInfo.environment["SHOT_EXAMPLE"] else { throw XCTSkip("SHOT_EXAMPLE names no file") }
        let window = Self.picture(1040, 680) { context in
            func fill(_ rect: CGRect, _ gray: CGFloat, _ red: CGFloat? = nil) {
                context.setFillColor(CGColor(srgbRed: red ?? gray, green: gray, blue: gray, alpha: 1))
                context.fill(rect)
            }
            fill(CGRect(x: 0, y: 610, width: 1040, height: 70), 0.93)
            for (index, red) in [0.98, 0.99, 0.3].enumerated() {
                context.setFillColor(CGColor(srgbRed: red, green: index == 0 ? 0.35 : 0.75, blue: 0.3, alpha: 1))
                context.fillEllipse(in: CGRect(x: 26 + index * 40, y: 633, width: 24, height: 24))
            }
            for line in 0 ..< 9 { fill(CGRect(x: 60, y: 520 - line * 52, width: line % 3 == 2 ? 520 : 880, height: 16), 0.75) }
        }
        let framed = try XCTUnwrap(ShotPicture.framed(window, scale: 2))
        try XCTUnwrap(ShotPicture.png(framed, scale: 2)).write(to: URL(filePath: path))
    }
}
