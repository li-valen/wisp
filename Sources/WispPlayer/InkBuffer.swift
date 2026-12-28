import CoreGraphics
import Foundation
import IOSurface

/// A piece of memory that ink is drawn into and that the window server shows as it is. So no frame is copied on its way to the screen.
///
/// Whoever draws into it has it for itself. That is up to `FramePress`, which only works on its own queue.
final class InkBuffer: @unchecked Sendable {
    let surface: IOSurface
    let pixels: CGSize
    private let context: CGContext

    private static let bytesPerPixel = 4
    private static let bgra: UInt32 = 0x4247_5241  // 'BGRA'

    /// Nil when there is no memory for it.
    init?(size: CGSize, scale: CGFloat) {
        let (width, height) = (Int((size.width * scale).rounded(.up)), Int((size.height * scale).rounded(.up)))
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let row = IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, width * Self.bytesPerPixel)
        guard let surface = IOSurface(properties: [
            .width: width, .height: height, .bytesPerElement: Self.bytesPerPixel, .bytesPerRow: row, .pixelFormat: Self.bgra,
        ]), let context = CGContext(
            data: surface.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: row, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        if let name = space.copyPropertyList() { surface.setAttachment(name, forKey: kIOSurfaceColorSpace as String) }
        (self.surface, self.context, pixels) = (surface, context, CGSize(width: width, height: height))
        // Ink is drawn with y pointing down.
        context.concatenate(CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: 0, ty: CGFloat(height)))
    }

    /// Wipes it and draws. The y axis points down, and the top left corner of the sheet is at zero.
    func draw(_ ink: (CGContext) -> Void) {
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        memset(surface.baseAddress, 0, surface.allocationSize)
        context.saveGState()
        ink(context)
        context.restoreGState()
        context.flush()
    }

    /// Whether the window server may still read it.
    var isShown: Bool { surface.isInUse }

    /// What is on it now. Later drawing does not change the picture.
    func picture() -> CGImage? { context.makeImage() }
}
