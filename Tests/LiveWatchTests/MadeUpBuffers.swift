import CoreGraphics
import CoreVideo
import ImageIO
import LiveWatchCore
import ScreenCaptureKit
import XCTest

// Pixel buffers like those of a capture stream, painted in memory. Nothing here looks at a real screen.

struct MadeUpColor: Equatable {
    let red: Double
    let green: Double
    let blue: Double

    static let white = MadeUpColor(red: 255, green: 255, blue: 255)
    static let brick = MadeUpColor(red: 200, green: 60, blue: 40)
    static let sea = MadeUpColor(red: 30, green: 90, blue: 200)

    /// BT.709, full range.
    var luma: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }
    var chroma: (blue: Double, red: Double) { ((blue - luma) / 1.8556 + 128, (red - luma) / 1.5748 + 128) }
}

enum MadeUpBuffer {
    static let format = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange

    /// One color all over, or one for each pixel. `padding` goes into the bytes at the end of each row.
    static func planes(
        width: Int = 320, height: Int = 200, padding: UInt8 = 0, matrix: CFString? = kCVImageBufferYCbCrMatrix_ITU_R_709_2,
        color: (_ x: Int, _ y: Int) -> MadeUpColor = { _, _ in .white }
    ) throws -> CVPixelBuffer {
        let buffer = try empty(width: width, height: height, format: format)
        if let matrix { CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, matrix, .shouldPropagate) }
        fill(buffer, plane: 0, padding: padding) { x, y in UInt8(color(x, y).luma.rounded()) }
        fill(buffer, plane: 1, padding: padding) { x, y in
            let chroma = color(x / 2 * 2, y * 2).chroma
            return UInt8((x.isMultiple(of: 2) ? chroma.blue : chroma.red).rounded())
        }
        return buffer
    }

    static func packed(width: Int = 320, height: Int = 200, color: MadeUpColor) throws -> CVPixelBuffer {
        let buffer = try empty(width: width, height: height, format: kCVPixelFormatType_32BGRA)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let bytes = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width {
                let pixel = bytes + y * CVPixelBufferGetBytesPerRow(buffer) + x * 4
                (pixel[0], pixel[1], pixel[2], pixel[3]) = (UInt8(color.blue), UInt8(color.green), UInt8(color.red), 255)
            }
        }
        return buffer
    }

    static func empty(width: Int, height: Int, format: OSType) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        // Rows of a real buffer end with a gap too.
        let options = [
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary, kCVPixelBufferBytesPerRowAlignmentKey: 256,
        ] as CFDictionary
        XCTAssertEqual(CVPixelBufferCreate(nil, width, height, format, options, &buffer), kCVReturnSuccess)
        return try XCTUnwrap(buffer)
    }

    /// As ScreenCaptureKit hands it over, with what it writes next to it.
    static func sample(
        _ status: SCFrameStatus?, shown: UInt64? = nil, drawn: [CGRect]? = nil, of buffer: CVPixelBuffer
    ) throws -> CMSampleBuffer {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        var made: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: buffer, formatDescription: try XCTUnwrap(format), sampleTiming: &timing,
            sampleBufferOut: &made
        )
        let sample = try XCTUnwrap(made)
        let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary]
        let info = try XCTUnwrap(list?.first)
        if let status { info[SCStreamFrameInfo.status.rawValue] = status.rawValue }
        if let shown { info[SCStreamFrameInfo.displayTime.rawValue] = shown }
        if let drawn { info[SCStreamFrameInfo.dirtyRects.rawValue] = drawn.map { NSValue(rect: $0) } }
        return sample
    }

    /// Changes one byte of a buffer that no picture has been made of yet.
    static func poke(_ buffer: CVPixelBuffer, plane: Int, x: Int, y: Int) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let start = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { return XCTFail("no such plane") }
        let byte = start + y * CVPixelBufferGetBytesPerRowOfPlane(buffer, plane) + x
        byte.assumingMemoryBound(to: UInt8.self).pointee ^= 0x40
    }

    private static func fill(_ buffer: CVPixelBuffer, plane: Int, padding: UInt8, byte: (_ x: Int, _ y: Int) -> UInt8) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let start = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { return XCTFail("no such plane") }
        let (width, stride) = (CVPixelBufferGetWidth(buffer), CVPixelBufferGetBytesPerRowOfPlane(buffer, plane))
        for y in 0..<CVPixelBufferGetHeightOfPlane(buffer, plane) {
            let row = (start + y * stride).assumingMemoryBound(to: UInt8.self)
            for x in 0..<stride { row[x] = x < width ? byte(x, y) : padding }
        }
    }
}

/// A JPEG, unpacked again to see what is on it.
struct Unpacked {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ jpeg: Data) throws {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, "public.jpeg")
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        (width, height) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        try pixels.withUnsafeMutableBytes { memory in
            let context = try XCTUnwrap(CGContext(
                data: memory.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                bytesPerRow: image.width * 4, space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        bytes = pixels
    }

    func color(x: Int, y: Int) -> MadeUpColor {
        let pixel = (y * width + x) * 4
        return MadeUpColor(red: Double(bytes[pixel]), green: Double(bytes[pixel + 1]), blue: Double(bytes[pixel + 2]))
    }

    /// Whether that pixel looks like the color, give or take what a JPEG does to it.
    func shows(_ color: MadeUpColor, x: Int, y: Int, within tolerance: Double = 6) -> Bool {
        let seen = self.color(x: x, y: y)
        return abs(seen.red - color.red) <= tolerance && abs(seen.green - color.green) <= tolerance
            && abs(seen.blue - color.blue) <= tolerance
    }
}
