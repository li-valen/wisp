/// A picture in shades of gray, one byte per pixel. This is what gets compared and searched. It is an ordinary value, so
/// unlike the frame it came from it may be kept. Never logged or saved.
public struct GrayImage: Equatable, Sendable {
    public let width: Int
    public let height: Int
    /// Row by row from the top, without gaps. 0 is black.
    public let bytes: [UInt8]

    /// Nil unless there is at least one pixel and exactly one byte for each.
    public init?(width: Int, height: Int, bytes: [UInt8]) {
        guard width > 0, height > 0, bytes.count == width * height else { return nil }
        self.width = width
        self.height = height
        self.bytes = bytes
    }

    public var bounds: PixelRect { PixelRect(x: 0, y: 0, width: width, height: height) }

    /// For a few pixels. Loops over a whole picture should go through `bytes.withUnsafeBufferPointer`.
    public subscript(x: Int, y: Int) -> UInt8 {
        precondition(bounds.contains(x: x, y: y), "outside the picture")
        return bytes[y * width + x]
    }

    /// The part of `area` that lies in the picture, or nil when none does.
    public func cropped(to area: PixelRect) -> GrayImage? {
        guard let part = bounds.intersection(area) else { return nil }
        let rows = (part.y..<part.maxY).flatMap { row in bytes[(row * width + part.x)..<(row * width + part.maxX)] }
        return GrayImage(width: part.width, height: part.height, bytes: rows)
    }
}

extension GrayImage: CustomStringConvertible, CustomDebugStringConvertible {
    /// Only the size, so that no picture ends up in a log or a test report by accident.
    public var description: String { "\(width) x \(height) gray" }
    public var debugDescription: String { description }
}
