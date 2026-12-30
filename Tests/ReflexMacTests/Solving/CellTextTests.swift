import CoreGraphics
import CoreText
import LiveWatchCore
import XCTest
@testable import ReflexCore
@testable import ReflexMac

/// Apple's recognizer on single cells of a board, as they stand on real pages: large and small, dark on light and light on dark.
final class CellTextTests: XCTestCase {
    private func read(_ all: [String], _ side: Int, _ font: String, ink: CGColor, ground: CGColor) -> [String?] {
        let area = PixelRect(x: 0, y: 0, width: side * all.count, height: side)
        let picture = ColorPicture(frame: area, at: 0, serial: 1) { bytes in
            guard let context = ColorPicture.context(bytes, area.width, area.height, stride: area.width * 4) else { return }
            context.setFillColor(ground)
            context.fill(CGRect(x: 0, y: 0, width: area.width, height: area.height))
            for (index, text) in all.enumerated() {
                let facts: [NSAttributedString.Key: Any] = [
                    .init(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, Double(side) * (text.count > 2 ? 0.36 : 0.5), nil), .init(kCTForegroundColorAttributeName as String): ink,
                ]
                let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: facts)), bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
                context.textPosition = CGPoint(x: Double(index * side) + Double(side) / 2 - bounds.midX, y: Double(side) / 2 - bounds.midY)
                CTLineDraw(line, context)
            }
        }
        return PictureReader(VisionReader()).cells(picture, all.indices.map { PixelRect(x: $0 * side, y: 0, width: side, height: side) })
    }

    func testDigitsAndNumbers() {
        let black = CGColor(gray: 0.13, alpha: 1), white = CGColor(gray: 1, alpha: 1), blue = CGColor(srgbRed: 0.16, green: 0.38, blue: 0.79, alpha: 1)
        let looks: [(Int, String, CGColor, CGColor)] = [
            (62, "Helvetica", black, white), (40, "Helvetica", blue, CGColor(srgbRed: 0.74, green: 0.84, blue: 1, alpha: 1)), (110, "Helvetica-Bold", CGColor(srgbRed: 0.47, green: 0.43, blue: 0.4, alpha: 1), CGColor(srgbRed: 0.93, green: 0.88, blue: 0.78, alpha: 1)),
            (80, "Georgia-Bold", white, CGColor(srgbRed: 0.96, green: 0.58, blue: 0.39, alpha: 1)),
        ]
        for (side, font, ink, ground) in looks {
            let digits = (1...9).map(String.init), numbers = ["16", "32", "64", "128", "256"]
            XCTAssertEqual(read(digits, side, font, ink: ink, ground: ground), digits, "\(side) \(font)")
            if side > 60 { XCTAssertEqual(read(numbers, side, font, ink: ink, ground: ground), numbers, "\(side) \(font)") }
        }
        XCTAssertEqual(read([" ", "7"], 60, "Helvetica", ink: black, ground: white), ["", "7"])
    }

    func testLetters() {
        let all = "ABCDEFGHJKLMNPRSTUVWXYZ".map(String.init)
        let read = read(all, 64, "Helvetica-Bold", ink: CGColor(gray: 1, alpha: 1), ground: CGColor(srgbRed: 0.42, green: 0.67, blue: 0.39, alpha: 1))
        XCTAssertGreaterThanOrEqual(zip(all, read).filter { $0 == $1?.uppercased() }.count, 21, "\(read)")
    }
}
