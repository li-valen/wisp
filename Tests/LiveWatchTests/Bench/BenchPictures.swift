import CoreVideo
import LiveWatchCore

struct BenchSize {
    let name: String
    let width: Int
    let height: Int
    /// Pictures per second.
    let updates: Int

    /// Every pixel of a 14-inch MacBook Pro, each time its display could draw. More than LiveScreen asks for.
    static let native = BenchSize(name: "3024 x 1964, 60 a second", width: 3024, height: 1964, updates: 60)
    /// What LiveScreen asks macOS for: the size Claude gets, and at most one picture in 33 ms.
    static let planned = BenchSize(name: "1596 x 1036, 30 a second", width: 1596, height: 1036, updates: 30)
}

/// What happens on the made-up screen.
enum BenchScene: String, CaseIterable {
    case still = "nothing moves"
    /// One new letter in every picture, which is faster than anybody types.
    case typing = "typing"
    /// A quarter of the screen is new in every picture.
    case video = "a video"
    /// The whole page moves in every picture. Nothing costs more to compare.
    case scrolling = "scrolling"
}

/// Drawn in memory beforehand, so that drawing does not count. In the format LiveScreen gets from macOS.
struct BenchPictures {
    struct NoBuffer: Error { let code: CVReturn }

    private static let count = 8

    let buffers: [CVPixelBuffer]

    init(_ scene: BenchScene, size: BenchSize) throws {
        buffers = try (0..<Self.count).map { try Self.buffer(Self.picture(scene, size, step: $0)) }
    }

    /// The same way LiveScreen gets it: the first plane, row by row.
    static func gray(_ buffer: CVPixelBuffer) -> GrayImage {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let (width, height) = (CVPixelBufferGetWidthOfPlane(buffer, 0), CVPixelBufferGetHeightOfPlane(buffer, 0))
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        guard let plane = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { preconditionFailure("no pixels") }
        let bytes = [UInt8](unsafeUninitializedCapacity: width * height) { target, count in
            for row in 0..<height {
                let line = UnsafeMutableRawBufferPointer(rebasing: UnsafeMutableRawBufferPointer(target)[(row * width)...])
                line.copyMemory(from: UnsafeRawBufferPointer(start: plane + row * rowBytes, count: width))
            }
            count = width * height
        }
        guard let gray = GrayImage(width: width, height: height, bytes: bytes) else { preconditionFailure("no pixels") }
        return gray
    }

    /// Lines of text: dark strokes on white, in rows with room between them.
    static func page(width: Int, height: Int, scrolledBy offset: Int) -> GrayImage {
        let bytes = [UInt8](unsafeUninitializedCapacity: width * height) { target, count in
            for y in 0..<height {
                let line = y + offset
                let isText = line % 24 < 14
                for x in 0..<width {
                    let mixed = (x / 2 &* 73_856_093 ^ line / 3 &* 19_349_663) &* 83_492_791
                    target[y * width + x] = isText && (mixed >> 12) & 3 == 0 ? 40 : 250
                }
            }
            count = width * height
        }
        guard let gray = GrayImage(width: width, height: height, bytes: bytes) else { preconditionFailure("no pixels") }
        return gray
    }

    private static func picture(_ scene: BenchScene, _ size: BenchSize, step: Int) -> GrayImage {
        let page = page(width: size.width, height: size.height, scrolledBy: scene == .scrolling ? step * 17 : 0)
        switch scene {
        case .still, .scrolling:
            return page
        case .typing:
            // As large as a 9-point letter, further right each time.
            let letter = PixelRect(x: size.width / 4 + step * 12, y: size.height / 2, width: 9, height: 12)
            return page.filling(letter) { _, _ in 0 }
        case .video:
            let area = PixelRect(x: 0, y: 0, width: size.width / 2, height: size.height / 2)
            return page.filling(area) { x, y in UInt8(truncatingIfNeeded: x + y + step * 40) }
        }
    }

    private static func buffer(_ gray: GrayImage) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let code = CVPixelBufferCreate(
            nil, gray.width, gray.height, kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &made
        )
        guard let buffer = made else { throw NoBuffer(code: code) }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let plane = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { throw NoBuffer(code: code) }
        let rowBytes = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        gray.bytes.withUnsafeBytes { bytes in
            for row in 0..<gray.height {
                let line = UnsafeRawBufferPointer(rebasing: bytes[(row * gray.width)..<((row + 1) * gray.width)])
                UnsafeMutableRawBufferPointer(start: plane + row * rowBytes, count: gray.width).copyMemory(from: line)
            }
        }
        return buffer
    }
}

private extension GrayImage {
    func filling(_ area: PixelRect, shade: (_ x: Int, _ y: Int) -> UInt8) -> GrayImage {
        var changed = bytes
        for y in area.y..<area.maxY {
            for x in area.x..<area.maxX { changed[y * width + x] = shade(x, y) }
        }
        return GrayImage(width: width, height: height, bytes: changed) ?? self
    }
}
