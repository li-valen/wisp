import AppKit
import XCTest
@testable import WispMath

/// `SHEET=<folder> swift test --filter ContactSheet` draws every line of the course, to judge the setting by eye.
final class ContactSheet: XCTestCase {
    func testDraw() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SHEET"] else { throw XCTSkip("Set SHEET to a folder") }
        await MathRenderer.warmUp()
        let lines = Course.lines + Course.broken
        for (page, start) in stride(from: 0, to: lines.count, by: 26).enumerated() {
            let part = lines[start..<min(start + 26, lines.count)].map { MathRenderer.drawing($0, size: 44, color: MathTint(0x2A1A2E)) }
            let half = (part.count + 1) / 2
            func height(_ column: ArraySlice<MathDrawing>) -> CGFloat { column.reduce(30) { $0 + $1.size.height + 26 } }
            let columns = [part[..<half], part[half...]]
            let pixels = Pixels(2000, Int(columns.map(height).max() ?? 0)) { cg in
                cg.setFillColor(MathTint(0xFFF4E8).cgColor)
                cg.fill(CGRect(x: 0, y: 0, width: 2000, height: 10_000))
                for (index, column) in columns.enumerated() {
                    var y: CGFloat = 30
                    for drawing in column {
                        drawing.draw(in: cg, at: CGPoint(x: 30 + CGFloat(index) * 1000, y: y))
                        y += drawing.size.height + 26
                    }
                }
            }
            let image = NSBitmapImageRep(cgImage: try XCTUnwrap(pixels.context.makeImage()))
            try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("sheet-\(page).png"))
        }
    }
}
