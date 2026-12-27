import CoreGraphics
import CoreText
import XCTest
@testable import WispCanvas

/// Marks over a screen full of text.
final class MarkTests: XCTestCase {
    private let screen = CGSize(width: 800, height: 500)
    private static let rowHeight: CGFloat = 40

    /// Rows of dark bars, as wide as words, on white. Only x from 40 to 360 has any.
    private var page: CGImage {
        let context = CGContext(
            data: nil, width: 1600, height: 1000, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1600, height: 1000))
        context.setFillColor(CGColor(gray: 0.1, alpha: 1))
        for row in 0 ..< 12 {
            for letter in stride(from: 80, to: 720, by: 8) {
                // The first row is at the top, and this context counts from the bottom.
                context.fill(CGRect(x: letter, y: 1000 - (row * 80 + 52), width: 4, height: 24))
            }
        }
        return context.makeImage()!
    }

    private func row(_ index: Int) -> CGRect { CGRect(x: 40, y: CGFloat(index) * Self.rowHeight + 14, width: 320, height: 12) }

    func testTheTextureKnowsWordsFromEmptyPaper() throws {
        let texture = try XCTUnwrap(ScreenTexture(page, size: screen))
        XCTAssertGreaterThan(texture.edges(in: row(3)), 500)
        XCTAssertEqual(texture.edges(in: CGRect(x: 400, y: 0, width: 380, height: 480)), 0)
        XCTAssertEqual(texture.edges(in: CGRect(x: 40, y: 134 + 14, width: 320, height: 20)), 0, accuracy: 1)
        XCTAssertEqual(texture.edges(in: CGRect(x: -50, y: -50, width: 10, height: 10)), 0)
        XCTAssertNil(ScreenTexture(data: Data("no picture".utf8), size: screen))
        XCTAssertNil(ScreenTexture(page, size: .zero))
        XCTAssertNotEqual(texture, ScreenTexture(page, size: screen))
        XCTAssertEqual(texture, texture)
    }

    func testPinsAndLabelsHideNoWords() throws {
        let texture = try XCTUnwrap(ScreenTexture(page, size: screen))
        for index in 2 ..< 10 {
            let spot = CGPoint(x: 300, y: row(index).midY)
            for command in [DrawCommand.step(number: 1, at: spot, label: "Pick this one"), .underline(at: CGPoint(x: 280, y: row(index).maxY), width: 80, label: "This one")] {
                let sheet = MarkSheet(marks: [command], size: screen, screenshot: screen, screen: 1, texture: texture)
                let tag = try XCTUnwrap(MarkLabels(bounds: CGRect(origin: .zero, size: screen), texture: texture).placed(sheet.shapes).first)
                XCTAssertLessThan(texture.edges(in: tag.frame), 10, "the label of row \(index) covers words")
                XCTAssertTrue(CGRect(origin: .zero, size: screen).contains(tag.frame))
                guard case .pin = sheet.shapes[0].kind else { continue }
                XCTAssertLessThan(texture.edges(in: sheet.shapes[0].anchor.insetBy(dx: 3, dy: 3)), 30, "pin \(index) covers words")
                XCTAssertEqual(sheet.shapes[0].anchor.midY, spot.y, accuracy: 1, "pin \(index) points at another row")
            }
        }
    }

    func testABoxRunsBetweenTheRowsAroundIt() throws {
        let texture = try XCTUnwrap(ScreenTexture(page, size: screen))
        let ground = MarkGround(bounds: CGRect(origin: .zero, size: screen), texture: texture)
        // Too tight at the top, where it would cut through the row above.
        let around = CGRect(x: 40, y: row(3).minY - 26, width: 320, height: 60)
        let fitted = ground.fitted(around)
        XCTAssertEqual(texture.edges(in: CGRect(x: fitted.minX, y: fitted.minY - 4, width: fitted.width, height: 8)), 0, accuracy: 60)
        XCTAssertEqual(MarkGround(bounds: ground.bounds).fitted(around), around.insetBy(dx: -5, dy: -5))
    }

    func testMakingATextureIsQuick() throws {
        #if DEBUG
        throw XCTSkip("Speed is checked in release: swift test -c release")
        #else
        let (page, size) = (page, CGSize(width: 1512, height: 982))
        let times = (0 ..< 20).map { _ in ContinuousClock().measure { _ = ScreenTexture(page, size: size) } }.sorted()
        print("texture of a 1512 by 982 screen: median \(times[10])")
        XCTAssertLessThan(times[10], .milliseconds(25))
        #endif
    }
}
