import CoreGraphics
import Foundation
import ImageIO
import WispHandsCore

/// A whole display at a quarter of its size and in gray. It shows where a part belongs, for a tenth of the tokens of a whole
/// picture; text cannot be read in it.
enum SmallOverview {
    private static let scale = 4
    private static let quality = 0.6

    /// Its pixels are four times as large, but each still leads to the place it shows.
    static func screen(number: Int, of display: LiveDisplay) -> ScreenFrame {
        let (width, height) = size(of: display.bounds)
        return ScreenFrame(number: number, pixelWidth: width, pixelHeight: height, frame: display.frame)
    }

    /// Made from the gray picture, because `FramePicture` only makes JPEGs of full size.
    static func jpeg(of gray: GrayImage) throws -> Data {
        let (width, height) = size(of: gray.bounds)
        let bytes = Data(averages(of: gray, width: width, height: height))
        let data = NSMutableData()
        guard let provider = CGDataProvider(data: bytes as CFData),
              let image = CGImage(
                  width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ),
              let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else {
            throw LiveFeedError.failed("the small picture could not be prepared")
        }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        )
        guard CGImageDestinationFinalize(destination) else {
            throw LiveFeedError.failed("the small picture could not be encoded")
        }
        return data as Data
    }

    private static func size(of bounds: PixelRect) -> (width: Int, height: Int) {
        (max((bounds.width + scale / 2) / scale, 1), max((bounds.height + scale / 2) / scale, 1))
    }

    /// The mean of the pixels that each small one stands for. Together these blocks cover the picture without gaps.
    private static func averages(of gray: GrayImage, width: Int, height: Int) -> [UInt8] {
        let columns = (0...width).map { $0 * gray.width / width }
        return gray.bytes.withUnsafeBufferPointer { bytes in
            (0..<height).flatMap { row in
                let lines = (row * gray.height / height)..<((row + 1) * gray.height / height)
                return (0..<width).map { column in
                    let across = columns[column]..<columns[column + 1]
                    var sum = 0
                    for line in lines {
                        for x in across { sum += Int(bytes[line * gray.width + x]) }
                    }
                    return UInt8(sum / max(lines.count * across.count, 1))
                }
            }
        }
    }
}
