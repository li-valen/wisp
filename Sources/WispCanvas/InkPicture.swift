import CoreGraphics

/// A drawing at rest, as pixels.
///
/// SwiftUI's own renderer is fast enough for every frame of a movement, but it gathers the edges of a drawing in blocks,
/// and leaves a jagged side on a shape that falls across two of them. Nobody sees that for a quarter of a second, but
/// everybody does afterward. Core Graphics draws every edge smooth, and a picture costs nothing to show again.
struct InkPicture: @unchecked Sendable {
    let image: CGImage
    /// Where it goes, in points. It covers only what has ink on it.
    let frame: CGRect

    private static let bytesPerPixel = 4
    /// Room for the soft edge of the outermost stroke.
    private static let margin: CGFloat = 2

    /// Nil when there is nothing to draw.
    init?(of elements: [InkElement], in size: CGSize, displayScale: CGFloat, stage: InkElement.Stage = .init()) {
        let scale = displayScale.isFinite && displayScale > 0 ? displayScale : 1
        let ink = elements.reduce(CGRect.null) { $0.union($1.inkBounds) }
        let area = ink.insetBy(dx: -Self.margin, dy: -Self.margin).intersection(CGRect(origin: .zero, size: size))
        guard !area.isNull, area.width >= 1, area.height >= 1 else { return nil }
        // Whole pixels, or the picture would be blurred when it is placed.
        let (left, top) = ((area.minX * scale).rounded(.down), (area.minY * scale).rounded(.down))
        let (width, height) = ((area.maxX * scale).rounded(.up) - left, (area.maxY * scale).rounded(.up) - top)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: Int(width), height: Int(height), bitsPerComponent: 8, bytesPerRow: Int(width) * Self.bytesPerPixel,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        // Ink is drawn with y pointing down.
        context.concatenate(CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: -left, ty: height + top))
        elements.forEach { $0.draw(in: context, stage) }
        guard let image = context.makeImage() else { return nil }
        self.image = image
        frame = CGRect(x: left / scale, y: top / scale, width: width / scale, height: height / scale)
    }
}

private extension InkElement {
    /// Everything its parts cover when it has arrived.
    var inkBounds: CGRect {
        parts.reduce(CGRect.null) { box, part in
            switch part {
            case let .fill(path, _): return box.union(path.boundingBoxOfPath)
            case let .stroke(_, path, _, _): return box.union(path.boundingBoxOfPath)
            case let .area(area, _, _, _): return box.union(area.insetBy(dx: -8, dy: -8))
            case let .text(text, origin, scale, _):
                // Slanted and tall letters reach a little past their line.
                let size = CGSize(width: text.size.width * scale, height: text.size.height * scale)
                return box.union(CGRect(origin: origin, size: size).insetBy(dx: -3 * scale, dy: -3 * scale))
            }
        }
    }
}
