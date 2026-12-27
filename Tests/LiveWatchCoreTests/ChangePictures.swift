import CoreGraphics
import CoreText
import LiveWatchCore

/// Pictures for the tests of ChangeWatch, drawn in memory.
enum ChangePictures {
    struct CannotDraw: Error {}

    /// Text in the system font on white, from the left edge. `shade` 0 is black.
    static func text(_ text: String, size: Double, shade: Double, width: Int, height: Int) throws -> GrayImage {
        var bytes = [UInt8](repeating: 255, count: width * height)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ), let font = CTFontCreateUIFontForLanguage(.system, size, nil) else { return false }
            let attributes = [
                kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: shade, alpha: 1),
            ] as [CFString: Any]
            guard let line = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary) else { return false }
            context.textPosition = CGPoint(x: 8.3, y: Double(height) / 3)
            CTLineDraw(CTLineCreateWithAttributedString(line), context)
            return true
        }
        guard isDrawn, let image = GrayImage(width: width, height: height, bytes: bytes) else { throw CannotDraw() }
        return image
    }
}
