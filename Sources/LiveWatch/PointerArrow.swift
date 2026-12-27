import CoreGraphics
import CoreImage
import LiveWatchCore

/// The mouse pointer for Claude's pictures. The real one is left out of the capture, so that moving the mouse is no change.
enum PointerArrow {
    private static let size = CGSize(width: 18, height: 26)
    /// From the arrow's top left corner. The white edge needs the room around it.
    private static let tip = CGPoint(x: 2, y: 2)
    private static let edge = 2.0
    /// From the tip, down and to the right, about as large as the real one is in a picture.
    private static let corners: [CGPoint] = [
        CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 17), CGPoint(x: 4, y: 13.5), CGPoint(x: 7, y: 20.5), CGPoint(x: 10, y: 19),
        CGPoint(x: 7, y: 12.5), CGPoint(x: 12.5, y: 12),
    ]
    private static let image = draw().map { CIImage(cgImage: $0) }

    /// `tip` is in pixels from the picture's top left corner. What sticks out of the picture is cut off by the caller.
    static func drawn(on picture: CIImage, tip place: CGPoint) throws -> CIImage {
        guard let image else { throw LiveFeedError.failed("no memory for the mouse pointer") }
        // Core Image counts from the bottom. Whole pixels keep the arrow sharp.
        let left = (place.x - tip.x).rounded()
        let bottom = (picture.extent.height - place.y + tip.y - size.height).rounded()
        return image.transformed(by: CGAffineTransform(translationX: left, y: bottom)).composited(over: picture)
    }

    private static func draw() -> CGImage? {
        guard let colors = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: colors,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.translateBy(x: tip.x, y: size.height - tip.y)
        context.scaleBy(x: 1, y: -1)
        context.setLineJoin(.round)
        context.setLineWidth(edge)
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        // The body goes on top, so that only the outer half of the edge shows and the tip is where it belongs.
        for part in [CGPathDrawingMode.stroke, .fill] {
            context.addLines(between: corners)
            context.closePath()
            context.drawPath(using: part)
        }
        return context.makeImage()
    }
}
