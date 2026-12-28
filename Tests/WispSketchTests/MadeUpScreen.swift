import AppKit
import CoreGraphics
import XCTest
@testable import WispSketch

/// A screen that was made up for these tests: a window with a toolbar, some notes, a table and a bit of code.
struct MadeUpScreen {
    static let size = CGSize(width: 1280, height: 800)
    static let formula = CGRect(x: 356, y: 268, width: 196, height: 22)
    static let loop = CGRect(x: 356, y: 486, width: 330, height: 92)
    static let button = CGRect(x: 1108, y: 74, width: 92, height: 30)
    static let icon = CGRect(x: 372, y: 78, width: 22, height: 22)
    static let table = CGRect(x: 780, y: 200, width: 400, height: 176)
    static let sentence = CGRect(x: 356, y: 390, width: 356, height: 22)

    let isDark: Bool
    var total = "41.80"

    private var ink: NSColor { isDark ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.13, alpha: 1) }
    private var paper: NSColor { isDark ? NSColor(red: 0.12, green: 0.12, blue: 0.14, alpha: 1) : .white }

    func image(scale: CGFloat = 2) throws -> CGImage {
        try picture(Self.size, scale: scale) { context in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            draw()
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func draw() {
        fill(CGRect(origin: .zero, size: Self.size), isDark ? NSColor(red: 0.2, green: 0.23, blue: 0.32, alpha: 1) : NSColor(red: 0.72, green: 0.8, blue: 0.88, alpha: 1))
        fill(CGRect(x: 60, y: 50, width: 1160, height: 700), paper, corner: 12)
        fill(CGRect(x: 60, y: 118, width: 230, height: 632), ink.withAlphaComponent(0.06))
        for (index, name) in ["Notes", "Reading list", "Week 9", "Week 10", "Questions"].enumerated() {
            text(name, 88, 140 + CGFloat(index) * 34, 14, index == 2 ? .semibold : .regular)
        }
        for x in stride(from: 330, to: 560, by: 42) { fill(CGRect(x: x + 2, y: 78, width: 22, height: 22), ink.withAlphaComponent(0.35), corner: 5) }
        fill(Self.button, NSColor.systemBlue, corner: 7)
        text("Publish", 1129, 80, 14, .semibold, .white)
        text("Compound interest", 356, 180, 26, .bold)
        text("Money that earns interest earns interest on the interest too.", 356, 228, 15)
        text("A = P(1 + r/n)^(nt)", 356, 268, 17, .medium)
        text("The more often it is added, the faster the amount grows, but", 356, 312, 15)
        text("never past the limit that e gives.", 356, 334, 15)
        text("Their going to add it every month now.", 356, 390, 18)
        for (index, line) in ["for month in 1...12 {", "    amount *= 1 + rate / 12", "    print(month, amount)", "}"].enumerated() {
            text(line, 356, 488 + CGFloat(index) * 23, 15, .regular, nil, isCode: true)
        }
        for (index, row) in [("Yearly", "38.10"), ("Monthly", "40.22"), ("Daily", total), ("Always", "42.05")].enumerated() {
            let y = 200 + CGFloat(index) * 44
            fill(CGRect(x: 780, y: y, width: 400, height: 43), ink.withAlphaComponent(index.isMultiple(of: 2) ? 0.07 : 0.03))
            text(row.0, 800, y + 11, 16)
            text(row.1, 1100, y + 11, 16, .medium)
        }
    }

    private func fill(_ frame: CGRect, _ color: NSColor, corner: CGFloat = 0) {
        color.setFill()
        NSBezierPath(roundedRect: frame, xRadius: corner, yRadius: corner).fill()
    }

    private func text(_ words: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight = .regular, _ color: NSColor? = nil, isCode: Bool = false) {
        let font = isCode ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        (words as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color ?? ink])
    }
}
