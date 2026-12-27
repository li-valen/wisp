import CoreGraphics
import CoreText
import CoreVideo
import Foundation
import ImageIO
import LiveWatchCore
import XCTest

/// Draws a `MadeUpMac` in memory, in shades of gray, as a capture stream would hand it over.
enum MadeUpMacPicture {
    private static let letters = 20.0  // points

    static func buffer(of things: [MadeUpMac.Thing], on display: LiveDisplay, at moment: Int) throws -> CVPixelBuffer {
        let gray = try gray(of: things, on: display, at: moment)
        let buffer = try MadeUpBuffer.empty(width: gray.width, height: gray.height, format: MadeUpBuffer.format)
        CVBufferSetAttachment(buffer, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let (luma, color) = (CVPixelBufferGetBaseAddressOfPlane(buffer, 0), CVPixelBufferGetBaseAddressOfPlane(buffer, 1))
        let (first, second) = (try XCTUnwrap(luma), try XCTUnwrap(color))
        gray.bytes.withUnsafeBytes { bytes in
            for row in 0..<gray.height {
                guard let start = bytes.baseAddress else { return }
                memcpy(first + row * CVPixelBufferGetBytesPerRowOfPlane(buffer, 0), start + row * gray.width, gray.width)
            }
        }
        memset(second, 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * CVPixelBufferGetHeightOfPlane(buffer, 1))
        return buffer
    }

    /// `moment` decides what a video shows.
    static func gray(of things: [MadeUpMac.Thing], on display: LiveDisplay, at moment: Int) throws -> GrayImage {
        let (width, height) = (display.pixelWidth, display.pixelHeight)
        let page = try context(width, height)
        page.setFillColor(gray: 0.55, alpha: 1)
        page.fill(CGRect(x: 0, y: 0, width: width, height: height))
        // From here on in points of the desktop, with y growing upward.
        page.scaleBy(x: Double(width) / display.frame.width, y: Double(height) / display.frame.height)
        page.translateBy(x: -display.frame.minX, y: display.frame.maxY)
        for thing in things where thing.frame.intersects(display.frame) { draw(thing, on: page, at: moment) }
        return try image(of: page)
    }

    private static func draw(_ thing: MadeUpMac.Thing, on page: CGContext, at moment: Int) {
        let frame = CGRect(x: thing.frame.minX, y: -thing.frame.maxY, width: thing.frame.width, height: thing.frame.height)
        page.setFillColor(gray: thing.shade * 0.7, alpha: 1)
        page.fill(frame)
        page.setFillColor(gray: thing.shade, alpha: 1)
        page.fill(frame.insetBy(dx: 1.5, dy: 1.5))
        if thing.isVideo { return play(in: frame, on: page, at: moment) }
        let attributes = [
            kCTFontAttributeName: CTFontCreateWithName("Helvetica" as CFString, letters, nil),
            kCTForegroundColorAttributeName: CGColor(gray: 0.1, alpha: 1),
        ] as CFDictionary
        guard let text = CFAttributedStringCreate(nil, thing.name as CFString, attributes) else { return }
        page.textPosition = CGPoint(x: frame.minX + 12, y: frame.maxY - letters - 6)
        CTLineDraw(CTLineCreateWithAttributedString(text), page)
    }

    /// Blocks of 30 points, each in another shade in every picture.
    private static func play(in frame: CGRect, on page: CGContext, at moment: Int) {
        for (index, x) in stride(from: frame.minX, to: frame.maxX, by: 30).enumerated() {
            for (row, y) in stride(from: frame.minY, to: frame.maxY, by: 30).enumerated() {
                page.setFillColor(gray: Double((index * 7 + row * 13 + moment * 5) % 16) / 16, alpha: 1)
                page.fill(CGRect(x: x, y: y, width: 30, height: 30).intersection(frame))
            }
        }
    }

    // MARK: - Pictures as bytes

    static func gray(ofJPEG data: Data) throws -> GrayImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let picture = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let page = try context(picture.width, picture.height)
        page.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        return try image(of: page)
    }

    private static func context(_ width: Int, _ height: Int) throws -> CGContext {
        try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: XCTUnwrap(CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)), bitmapInfo: 0
        ))
    }

    private static func image(of page: CGContext) throws -> GrayImage {
        let bytes = try XCTUnwrap(page.data).assumingMemoryBound(to: UInt8.self)
        let buffer = UnsafeBufferPointer(start: bytes, count: page.width * page.height)
        return try XCTUnwrap(GrayImage(width: page.width, height: page.height, bytes: Array(buffer)))
    }
}
