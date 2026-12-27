import CoreImage
import CoreVideo
import ImageIO
import LiveWatchCore
import VideoToolbox

/// A picture as it came from the capture: brightness in one plane, color in the other, in the stream's own buffer. A JPEG is
/// only made when someone asks for one.
///
/// The stream has only a few of these buffers, so let go of a picture that is not needed any more.
struct BufferPicture: FramePicture, @unchecked Sendable {  // the buffer is never written to after `init`
    static let format = kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
    /// As in Wisp's `ScreenCapture`, where it says why.
    private static let jpegQuality = 0.6
    private static var matrix: CFString { kCVImageBufferYCbCrMatrix_ITU_R_709_2 }
    private static let colors = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    /// The processor is as fast here as the graphics chip and does not have to wait for it.
    private static let context = CIContext(options: [.useSoftwareRenderer: true, .cacheIntermediates: false])

    let buffer: CVPixelBuffer
    let gray: GrayImage

    /// Nil for any format but `format`: there, the first plane is the gray picture.
    init?(_ buffer: CVPixelBuffer) {
        guard CVPixelBufferGetPixelFormatType(buffer) == Self.format, let gray = Self.gray(of: buffer) else { return nil }
        self.buffer = buffer
        self.gray = gray
        // Without a word about it, the colors would be read as those of old television.
        if CVBufferCopyAttachment(buffer, kCVImageBufferYCbCrMatrixKey, nil) == nil {
            CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, Self.matrix, .shouldPropagate)
        }
    }

    /// Single pictures are asked for in the stream's format, but nothing promises that they come in it.
    static func converting(_ buffer: CVPixelBuffer) throws -> BufferPicture {
        if let picture = BufferPicture(buffer) { return picture }
        var copy: CVPixelBuffer?
        CVPixelBufferCreate(nil, CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), format, nil, &copy)
        var session: VTPixelTransferSession?
        VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
        guard let copy, let session else { throw LiveFeedError.failed("no memory for a picture") }
        VTSessionSetProperty(session, key: kVTPixelTransferPropertyKey_DestinationYCbCrMatrix, value: matrix)
        let status = VTPixelTransferSessionTransferImage(session, from: buffer, to: copy)
        guard status == noErr, let picture = BufferPicture(copy) else {
            throw LiveFeedError.failed("the picture has an unknown format (\(status))")
        }
        return picture
    }

    // MARK: - The same pixels

    /// Whether the buffer holds exactly this picture. `row` is where a difference is most likely, if there is one.
    func shows(_ other: CVPixelBuffer, lookingFirstAt row: Int = 0) -> Bool {
        guard CVPixelBufferGetPixelFormatType(other) == Self.format,
              CVPixelBufferGetWidth(other) == gray.width, CVPixelBufferGetHeight(other) == gray.height else { return false }
        let isSame = Self.reading(buffer) {
            Self.reading(other) {
                Self.isSame(buffer, other, plane: 0, from: row) && Self.isSame(buffer, other, plane: 1, from: row / 2)
            }
        }
        return isSame ?? false
    }

    private static func isSame(_ one: CVPixelBuffer, _ other: CVPixelBuffer, plane: Int, from row: Int) -> Bool {
        guard let first = CVPixelBufferGetBaseAddressOfPlane(one, plane),
              let second = CVPixelBufferGetBaseAddressOfPlane(other, plane) else { return false }
        let (firstStride, secondStride) = (
            CVPixelBufferGetBytesPerRowOfPlane(one, plane), CVPixelBufferGetBytesPerRowOfPlane(other, plane)
        )
        let rows = CVPixelBufferGetHeightOfPlane(one, plane)
        // Two bytes of color for every two pixels, so both planes have rows of the same length.
        let length = CVPixelBufferGetWidthOfPlane(one, plane) * (plane + 1)
        let start = min(max(row, 0), rows)
        return [start..<rows, 0..<start].allSatisfy { range in
            range.allSatisfy { memcmp(first + $0 * firstStride, second + $0 * secondStride, length) == 0 }
        }
    }

    // MARK: - Reading the buffer

    private static func gray(of buffer: CVPixelBuffer) -> GrayImage? {
        let (width, height) = (CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer))
        let bytes: [UInt8]? = reading(buffer) {
            guard let start = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return [] }
            let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
            return [UInt8](unsafeUninitializedCapacity: width * height) { memory, count in
                guard let target = memory.baseAddress else { return }
                for row in 0..<height { memcpy(target + row * width, start + row * stride, width) }
                count = width * height
            }
        }
        return bytes.flatMap { GrayImage(width: width, height: height, bytes: $0) }
    }

    /// Nil when the buffer cannot be read.
    private static func reading<Result>(_ buffer: CVPixelBuffer, _ work: () -> Result?) -> Result? {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        return work()
    }

    // MARK: - JPEG

    func jpeg(of part: PixelRect, pointer: CGPoint?) throws -> Data {
        guard !part.isEmpty, gray.bounds.contains(part) else { throw LiveFeedError.failed("that part is not in the picture") }
        // The stream is asked for sRGB, whatever the buffer says about itself.
        let whole = CIImage(cvPixelBuffer: buffer, options: [.colorSpace: Self.colors])
        // Core Image counts from the bottom.
        let area = CGRect(x: part.x, y: gray.height - part.maxY, width: part.width, height: part.height)
        let isPointerIn = pointer.map { part.contains(x: Int($0.x.rounded(.down)), y: Int($0.y.rounded(.down))) } ?? false
        let image = isPointerIn ? try PointerArrow.drawn(on: whole, tip: pointer ?? .zero) : whole
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let jpeg = Self.context.jpegRepresentation(
            of: image.cropped(to: area), colorSpace: Self.colors, options: [quality: Self.jpegQuality]
        ) else { throw LiveFeedError.failed("the picture could not be turned into a JPEG") }
        return jpeg
    }
}
