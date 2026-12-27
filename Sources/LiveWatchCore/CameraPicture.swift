import Accelerate
import CoreGraphics
import Foundation
import ImageIO

extension GrayImage {
    /// A picture that Claude got as a JPEG, in the same shades as a frame of the live view. Nil if that cannot be read. Takes a few
    /// milliseconds for a whole screen, so stay off the main thread.
    public init?(jpeg: Data) {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let picture = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let colors = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let (width, height) = (picture.width, picture.height)
        guard let page = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: colors,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        page.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let pixels = page.data, let bytes = Self.brightness(of: pixels, width: width, height: height) else { return nil }
        self.init(width: width, height: height, bytes: bytes)
    }

    /// The same mixture as in the first plane of the capture's format: ITU-R 709, all of 0 to 255.
    private static func brightness(of pixels: UnsafeMutableRawPointer, width: Int, height: Int) -> [UInt8]? {
        let one: Int32 = 1 << 12
        // Red, green, blue and nothing, in that order. Together they make one.
        let shares = [Int16(871), 2929, 296, 0]
        var picture = vImage_Buffer(
            data: pixels, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width * 4
        )
        var status = kvImageNoError
        let bytes = [UInt8](unsafeUninitializedCapacity: width * height) { memory, count in
            var gray = vImage_Buffer(
                data: memory.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: width
            )
            status = vImageMatrixMultiply_ARGB8888ToPlanar8(
                &picture, &gray, shares, one, nil, one / 2, vImage_Flags(kvImageNoFlags)
            )
            count = status == kvImageNoError ? width * height : 0
        }
        return status == kvImageNoError ? bytes : nil
    }
}
