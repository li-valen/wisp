import CoreGraphics
import Darwin
import LiveWatchCore

/// One moment of the area that a reflex works in: four bytes a pixel, blue, green, red and one that says nothing, as the capture hands them over. Never changes
/// once it is made. Never logged or saved.
public final class ColorPicture: @unchecked Sendable {
    /// Where the area lies in the picture that Claude had. All places in here are pixels of that one.
    public let frame: PixelRect
    /// When it was on the screen, by the clock of the reflex.
    public let at: Double
    /// Counts up. Zero is the picture that Claude had.
    public let serial: Int
    private let bytes: UnsafeMutablePointer<UInt8>

    /// - Parameter fill: Writes the pixels, row by row without gaps.
    public init(frame: PixelRect, at: Double, serial: Int, fill: (UnsafeMutablePointer<UInt8>) -> Void) {
        (self.frame, self.at, self.serial) = (frame, at, serial)
        bytes = .allocate(capacity: max(frame.area * 4, 4))
        fill(bytes)
    }

    deinit { bytes.deallocate() }

    /// From a picture of the whole screen, or whatever size it has, the part that `frame` names.
    public convenience init?(_ image: CGImage, whole: (width: Int, height: Int), frame: PixelRect, at: Double, serial: Int) {
        guard !frame.isEmpty else { return nil }
        var isDrawn = false
        self.init(frame: frame, at: at, serial: serial) { bytes in
            guard let context = Self.context(bytes, frame.width, frame.height, stride: frame.width * 4) else { return }
            // Core Graphics counts from the bottom.
            context.draw(image, in: CGRect(x: -frame.x, y: frame.maxY - whole.height, width: whole.width, height: whole.height))
            isDrawn = true
        }
        if !isDrawn { return nil }
    }

    public var stride: Int { frame.width * 4 }

    /// The first byte of that pixel, which has to be in `frame`.
    func pixel(_ x: Int, _ y: Int) -> UnsafePointer<UInt8> { UnsafePointer(bytes + (y - frame.y) * stride + (x - frame.x) * 4) }

    func color(_ x: Int, _ y: Int) -> PixelColor {
        let pixel = pixel(x, y)
        return PixelColor(red: Int(pixel[2]), green: Int(pixel[1]), blue: Int(pixel[0]))
    }

    /// The part as an image of its own.
    public func image(of part: PixelRect) -> CGImage? {
        guard let part = part.intersection(frame) else { return nil }
        let start = UnsafeMutablePointer(mutating: pixel(part.x, part.y))
        return Self.context(start, part.width, part.height, stride: stride)?.makeImage()
    }

    private static let colors = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    private static let format = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    static func context(_ bytes: UnsafeMutablePointer<UInt8>?, _ width: Int, _ height: Int, stride: Int) -> CGContext? {
        CGContext(data: bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: stride, space: colors, bitmapInfo: format)
    }

    /// The same, but at those places it shows what the other one shows there.
    /// - Parameter kept: These stay as they are, also where the places cover them.
    func showing(_ other: ColorPicture, at places: [PixelRect], but kept: [PixelRect] = []) -> ColorPicture {
        ColorPicture(frame: frame, at: at, serial: serial) { copy in
            copy.update(from: bytes, count: frame.area * 4)
            for (places, source) in [(places, other), (kept, self)] {
                for place in places.compactMap({ $0.intersection(frame) }) {
                    for y in place.y..<place.maxY {
                        (copy + (y - frame.y) * stride + (place.x - frame.x) * 4).update(from: source.pixel(place.x, y), count: place.width * 4)
                    }
                }
            }
        }
    }

    /// Whether it is the same there to the last pixel.
    func isSame(as other: ColorPicture, in area: PixelRect) -> Bool {
        guard frame == other.frame, let area = area.intersection(frame) else { return false }
        return self === other || (area.y..<area.maxY).allSatisfy { memcmp(pixel(area.x, $0), other.pixel(area.x, $0), area.width * 4) == 0 }
    }

    /// Whether the two show the same there, up to the noise of a JPEG.
    func shows(_ other: ColorPicture, in area: PixelRect, step: Int = 2) -> Bool {
        guard let area = area.intersection(frame) else { return true }
        return differing(area, step: step) { other.pixel($0, $1) } * 100 <= (area.width / step) * (area.height / step)
    }

    private func differing(_ area: PixelRect, step: Int, from other: (Int, Int) -> UnsafePointer<UInt8>) -> Int {
        var count = 0
        for row in 0..<area.height / step {
            var (one, two) = (pixel(area.x, area.y + row * step), other(area.x, area.y + row * step))
            for _ in 0..<area.width / step {
                if PixelColor.distance(one, two) > PixelColor.noise { count += 1 }
                one += 4 * step
                two += 4 * step
            }
        }
        return count
    }

    // MARK: - How one place looked

    /// Small enough to be remembered for every click.
    struct Patch {
        let box: PixelRect
        fileprivate let bytes: [UInt8]

        /// The same look at another place. Nil if that is not as large.
        func moved(to other: PixelRect) -> Patch? { (box.width, box.height) == (other.width, other.height) ? Patch(box: other, bytes: bytes) : nil }
    }

    func patch(_ box: PixelRect) -> Patch {
        guard let box = box.intersection(frame) else { return Patch(box: PixelRect(x: 0, y: 0, width: 0, height: 0), bytes: []) }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(box.area * 4)
        for y in box.y..<box.maxY { bytes.append(contentsOf: UnsafeBufferPointer(start: pixel(box.x, y), count: box.width * 4)) }
        return Patch(box: box, bytes: bytes)
    }

    func shows(_ patch: Patch) -> Bool {
        let box = patch.box
        guard !box.isEmpty, frame.contains(box) else { return false }
        return patch.bytes.withUnsafeBufferPointer { all in
            guard let start = all.baseAddress else { return false }
            return differing(box, step: 1) { x, y in start + ((y - box.y) * box.width + (x - box.x)) * 4 } * 100 <= box.area
        }
    }
}

struct PixelColor: Equatable, Sendable {
    /// Two pixels that differ by no more than this, all three colors together, count as the same.
    static let noise = 60

    let red: Int, green: Int, blue: Int

    func distance(to other: PixelColor) -> Int { abs(red - other.red) + abs(green - other.green) + abs(blue - other.blue) }

    @inline(__always)
    static func distance(_ one: UnsafePointer<UInt8>, _ two: UnsafePointer<UInt8>) -> Int {
        abs(Int(one[0]) - Int(two[0])) + abs(Int(one[1]) - Int(two[1])) + abs(Int(one[2]) - Int(two[2]))
    }
}

extension PixelRect {
    var midX: Int { x + width / 2 }
    var midY: Int { y + height / 2 }
    func containsMiddle(of other: PixelRect) -> Bool { contains(x: other.midX, y: other.midY) }
    /// Whether the other one can be the same thing a moment later: many come in from their middle, or turn around like a card.
    func grows(into other: PixelRect) -> Bool {
        abs(width - other.width) <= 8 || abs(height - other.height) <= 8 || abs(midX - other.midX) * 4 <= other.width && abs(midY - other.midY) * 4 <= other.height
    }
    /// Around a place that has no size of its own.
    static func around(_ x: Int, _ y: Int, _ side: Int = 4) -> PixelRect { PixelRect(x: x - side / 2, y: y - side / 2, width: side, height: side) }
}
