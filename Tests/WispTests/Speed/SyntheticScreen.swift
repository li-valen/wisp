import AppKit
import WispCore
@testable import Wisp

/// A drawn 3024 x 1964 display with a window full of text, so that it compresses like a real one.
enum SyntheticScreen {
    static let pixels = PixelSize(width: 3024, height: 1964)
    private static let text = "The quick report shows that sales in March rose by 14 percent while returns fell. "

    /// Already at the size it is sent at, because ScreenCaptureKit scales while it captures.
    @MainActor
    static func picture() -> CGImage {
        let full = drawing(pixels) { context in
            context.setFillColor(CGColor(red: 0.25, green: 0.35, blue: 0.6, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
            context.setFillColor(.white)
            context.fill(CGRect(x: 120, y: 120, width: pixels.width - 240, height: pixels.height - 260))
            let style: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 26), .foregroundColor: NSColor.black]
            for (row, y) in stride(from: 150, to: pixels.height - 180, by: 40).enumerated() {
                let line = String(repeating: text, count: 3).dropFirst(row % 40).prefix(200)
                (String(line) as NSString).draw(at: CGPoint(x: 150, y: y), withAttributes: style)
            }
        }
        let size = ScreenCapture.pictureSize(for: pixels)
        return drawing(size) { context in
            context.interpolationQuality = .high
            context.draw(full, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        }
    }

    @MainActor
    static func blank(_ size: PixelSize) -> CGImage { drawing(size) { _ in } }

    @MainActor
    private static func drawing(_ size: PixelSize, _ draw: (CGContext) -> Void) -> CGImage {
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let context = CGContext(
            data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info
        )!
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        defer { NSGraphicsContext.current = nil }
        draw(context)
        return context.makeImage()!
    }
}
