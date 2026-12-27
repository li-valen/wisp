import CoreGraphics
import Foundation
import HeadStartCore
import ImageIO

extension ScreenSketch {
    /// Makes a tiny copy of a picture. Nil if the data is no picture. Takes a few milliseconds, so stay off the main thread.
    public init?(picture: Data) {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: Self.edge,
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(picture as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        self.init(drawing: small)
    }

    private init?(drawing image: CGImage) {
        let rowBytes = image.width * 4
        var cells = [UInt8](repeating: 0, count: rowBytes * image.height)
        let isDrawn = cells.withUnsafeMutableBytes { bytes in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
                data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: rowBytes,
                space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard isDrawn else { return nil }
        self.init(width: image.width, cells: cells)
    }
}

extension ScreenSketch {
    /// Whether the pictures of two moments show the same, screen by screen. False if one of them cannot be read.
    public static func areAlike(_ earlier: [Data], _ later: [Data]) async -> Bool {
        guard earlier.count == later.count else { return false }
        return await withTaskGroup(of: Bool.self) { group in
            for (one, other) in zip(earlier, later) {
                group.addTask {
                    if one == other { return true }
                    guard let one = ScreenSketch(picture: one), let other = ScreenSketch(picture: other) else { return false }
                    return one.isLike(other)
                }
            }
            return await group.allSatisfy { $0 }
        }
    }
}
