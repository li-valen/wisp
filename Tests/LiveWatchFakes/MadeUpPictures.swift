import CoreGraphics
import Foundation
import ImageIO
import LiveWatchCore
import WispHandsCore

// Pictures drawn in memory. Nothing here looks at a real screen.

public extension LiveDisplay {
    /// 480 x 300 points shown on 320 x 200 pixels, so that mixing up the two does not go unnoticed.
    static func madeUp(id: CGDirectDisplayID = 1, x: Double = 0, y: Double = 0) -> LiveDisplay {
        LiveDisplay(id: id, pixelWidth: 320, pixelHeight: 200, frame: CGRect(x: x, y: y, width: 480, height: 300))
    }
}

public extension GrayImage {
    /// One shade all over.
    static func plain(width: Int = 320, height: Int = 200, shade: UInt8 = 230) -> GrayImage {
        madeUp(width: width, height: height) { _, _ in shade }
    }

    /// Blocks of 4 x 4 pixels in shades that look random, but are the same every time. No two places look alike, so that
    /// something can be found again.
    static func speckled(width: Int = 320, height: Int = 200, seed: Int = 1) -> GrayImage {
        madeUp(width: width, height: height) { x, y in
            var mixed = UInt64(truncatingIfNeeded: (x / 4) &* 73_856_093 ^ (y / 4) &* 19_349_663 ^ seed &* 83_492_791)
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return UInt8(truncatingIfNeeded: mixed ^ (mixed >> 31))
        }
    }

    static func madeUp(width: Int, height: Int, shade: (_ x: Int, _ y: Int) -> UInt8) -> GrayImage {
        let bytes = (0..<height).flatMap { y in (0..<width).map { x in shade(x, y) } }
        guard let image = GrayImage(width: width, height: height, bytes: bytes) else {
            preconditionFailure("a made-up picture needs at least one pixel")
        }
        return image
    }

    /// With that area in one shade.
    func painting(_ area: PixelRect, shade: UInt8) -> GrayImage {
        pasting(.plain(width: max(area.width, 1), height: max(area.height, 1), shade: shade), x: area.x, y: area.y)
    }

    /// With the other picture on top, its top left corner there. What sticks out is cut off.
    func pasting(_ other: GrayImage, x left: Int, y top: Int) -> GrayImage {
        let covered = PixelRect(x: left, y: top, width: other.width, height: other.height)
        return .madeUp(width: width, height: height) { x, y in
            covered.contains(x: x, y: y) ? other[x - left, y - top] : self[x, y]
        }
    }

    /// With what is in that area moved, as an element or a scrolled page is. It leaves `shade` behind.
    func moving(_ area: PixelRect, right: Int, down: Int, leaving shade: UInt8 = 230) -> GrayImage {
        guard let piece = cropped(to: area) else { return self }
        return painting(area, shade: shade).pasting(piece, x: area.x + right, y: area.y + down)
    }
}

/// Its JPEG is a short text that says what was asked for.
public struct MadeUpPicture: FramePicture {
    public let serial: Int
    public let error: LiveFeedError?

    public init(serial: Int, error: LiveFeedError? = nil) {
        self.serial = serial
        self.error = error
    }

    public func jpeg(of part: PixelRect, pointer: CGPoint?) throws -> Data {
        if let error { throw error }
        let place = pointer.map { ", pointer \(Int($0.x)),\(Int($0.y))" } ?? ""
        return Data("frame \(serial): \(part.x),\(part.y) \(part.width)x\(part.height)\(place)".utf8)
    }
}

public extension LiveFrame {
    static func madeUp(
        _ gray: GrayImage, on display: LiveDisplay = .madeUp(), serial: Int = 1, at capturedAt: ContinuousClock.Instant,
        seenAt: ContinuousClock.Instant? = nil
    ) -> LiveFrame {
        LiveFrame(
            display: display, serial: serial, capturedAt: capturedAt, seenAt: seenAt, gray: gray,
            picture: MadeUpPicture(serial: serial)
        )
    }
}

// MARK: - The camera

public extension HandsPicture {
    /// What the camera has taken of that screen, for a feed whose pictures are not real ones. Without `quality` it loses nothing.
    static func fromCamera(_ gray: GrayImage, of screen: ScreenFrame, quality: Double? = nil) -> HandsPicture {
        HandsPicture(jpeg: gray.encoded(quality: quality), label: "Screen \(screen.number)", screen: screen)
    }
}

public extension GrayImage {
    /// As a JPEG, or as a PNG without `quality`: whoever reads pictures reads both.
    func encoded(quality: Double? = nil) -> Data {
        let colors: [UInt8] = bytes.flatMap { shade -> [UInt8] in [shade, shade, shade, 255] }
        let data = NSMutableData()
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(colors) as CFData),
              let image = CGImage(
                  width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: provider, decode: nil,
                  shouldInterpolate: false, intent: .defaultIntent
              ),
              let target = CGImageDestinationCreateWithData(
                  data, (quality == nil ? "public.png" : "public.jpeg") as CFString, 1, nil
              ) else { preconditionFailure("a made-up picture could not be encoded") }
        let options = quality.map { [kCGImageDestinationLossyCompressionQuality: $0] as CFDictionary }
        CGImageDestinationAddImage(target, image, options)
        precondition(CGImageDestinationFinalize(target), "a made-up picture could not be encoded")
        return data as Data
    }
}
