import CoreGraphics
@testable import WispMath

/// A small bitmap, y pointing down like the board's.
struct Pixels {
    let context: CGContext
    let width: Int
    let height: Int

    init(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) {
        (self.width, self.height) = (width, height)
        context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        draw(context)
    }

    subscript(x: Int, y: Int) -> (red: Int, green: Int, blue: Int, alpha: Int) {
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self) + (y * width + x) * 4
        return (Int(bytes[0]), Int(bytes[1]), Int(bytes[2]), Int(bytes[3]))
    }

    /// The smallest rectangle around everything that is at least half opaque.
    var ink: CGRect? {
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        var (minX, minY, maxX, maxY) = (width, height, -1, -1)
        for y in 0..<height {
            for x in 0..<width where bytes[(y * width + x) * 4 + 3] > 127 {
                (minX, minY, maxX, maxY) = (min(minX, x), min(minY, y), max(maxX, x), max(maxY, y))
            }
        }
        return maxX < 0 ? nil : CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    static func ink(of drawing: MathDrawing, margin: CGFloat = 40) -> CGRect? {
        let (width, height) = (Int(drawing.size.width + margin * 2), Int(drawing.size.height + margin * 2))
        return Pixels(width, height) { drawing.draw(in: $0, at: CGPoint(x: margin, y: margin)) }.ink?.offsetBy(dx: -margin, dy: -margin)
    }
}
