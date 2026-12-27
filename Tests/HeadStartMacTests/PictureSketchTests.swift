import CoreText
import HeadStartCore
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import HeadStartMac

/// Pictures drawn in memory, made into JPEGs as Wisp does it. Nothing is captured.
final class PictureSketchTests: XCTestCase {
    private struct Failed: Error {}

    private static let size = CGSize(width: 1600, height: 1000)

    /// A window full of text in the size of a terminal, with changes.
    private func picture(_ change: (CGContext) -> Void = { _ in }) throws -> Data {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: Int(Self.size.width), height: Int(Self.size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { throw Failed() }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(origin: .zero, size: Self.size))
        for line in 0..<40 { write("line \(line): compiling the module and linking the program", at: 20 + line * 22, in: context) }
        change(context)
        guard let image = context.makeImage() else { throw Failed() }
        return try jpeg(image)
    }

    private func write(_ text: String, at y: Int, x: Int = 40, in context: CGContext) {
        let font = CTFontCreateWithName("Menlo" as CFString, 14, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
        ]))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, context)
    }

    private func jpeg(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw Failed()
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failed() }
        return data as Data
    }

    func testABlinkingCursorAndTheClockDoNotCount() async throws {
        let before = try picture { write("02:29", at: 975, x: 1500, in: $0) }
        let clock = try picture { write("02:30", at: 975, x: 1500, in: $0) }
        let cursor = try picture {
            write("02:29", at: 975, x: 1500, in: $0)
            $0.fill(CGRect(x: 901, y: 400, width: 2, height: 18))
        }
        for other in [before, clock, cursor] {
            let isAlike = await ScreenSketch.areAlike([before], [other])
            XCTAssertTrue(isAlike)
        }
    }

    func testAPageThatFinishedOrALineThatWasPrintedCounts() async throws {
        let before = try picture { write("Building...", at: 940, in: $0) }
        let failed = try picture { write("Build failed", at: 940, in: $0) }
        let line = try picture {
            write("Building...", at: 940, in: $0)
            write("error: no such module", at: 906, in: $0)
        }
        let badge = try picture {
            write("Building...", at: 940, in: $0)
            $0.setFillColor(CGColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1))
            $0.fill(CGRect(x: 800, y: 500, width: 60, height: 20))
        }
        for other in [failed, line, badge] {
            let isAlike = await ScreenSketch.areAlike([before], [other])
            XCTAssertFalse(isAlike)
        }
    }

    func testOtherScreensAndUnreadablePicturesAreNotAlike() async throws {
        let picture = try picture()
        for (one, other) in [([picture], [picture, picture]), ([picture], [Data("no picture".utf8)])] {
            let isAlike = await ScreenSketch.areAlike(one, other)
            XCTAssertFalse(isAlike)
        }
    }

    /// Only prints the time it takes, as other work on the Mac would make a limit fail now and then.
    func testHowLongTwoScreensTake() async throws {
        let (one, other) = (try picture(), try picture { write("done", at: 940, in: $0) })
        var times: [Duration] = []
        for _ in 0..<20 {
            let start = ContinuousClock.now
            _ = await ScreenSketch.areAlike([one, one], [other, other])
            times += [ContinuousClock.now - start]
        }
        print("MEASURED: comparing two screens takes \(times.sorted()[10] / .milliseconds(1)) ms, median of 20")
    }
}
