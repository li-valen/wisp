import SwiftUI

/// Where the marks on a screen have ink, labels included. The canvas looks for a quiet place for each label by itself and does
/// not say which, so this draws the marks once more, small and into memory. That takes a few milliseconds.
struct MarkInk {
    private static let scale: CGFloat = 0.25
    /// Fainter than this is only the edge of a shadow.
    private static let faint: UInt8 = 24

    private let frame: CGRect
    private let (width, height): (Int, Int)
    /// How strong the ink is, row by row from the top.
    private let strength: [UInt8]

    /// Nil when nothing is drawn there.
    @MainActor
    init?(on screen: DrawnScreen) {
        guard !screen.marks.isEmpty else { return nil }
        let renderer = ImageRenderer(content: MarksLayer(screen: screen, progress: 1))
        renderer.scale = Self.scale
        guard let image = renderer.cgImage else { return nil }
        (frame, width, height) = (screen.displayFrame, image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: width * height)
        let isDrawn = pixels.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return context != nil
        }
        guard isDrawn else { return nil }
        strength = pixels
    }

    /// How much of an area on the desktop is inked, in square points.
    func covered(in area: CGRect) -> CGFloat {
        let columns = Int(((area.minX - frame.minX) * Self.scale).rounded(.down))..<Int(((area.maxX - frame.minX) * Self.scale).rounded(.up))
        let rows = Int(((frame.maxY - area.maxY) * Self.scale).rounded(.down))..<Int(((frame.maxY - area.minY) * Self.scale).rounded(.up))
        let inked = rows.clamped(to: 0..<height).reduce(0) { sum, row in
            sum + columns.clamped(to: 0..<width).count { strength[row * width + $0] > Self.faint }
        }
        return CGFloat(inked) / (Self.scale * Self.scale)
    }
}
