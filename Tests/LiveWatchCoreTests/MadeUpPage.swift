import CoreGraphics
import CoreText
import Foundation
import LiveWatchCore
import XCTest

/// A list with real letters, drawn in memory at the display's own size and scaled down like a picture for Claude. A page
/// that scrolls by whole display pixels moves by a fraction of a picture pixel, which changes every letter a little.
struct MadeUpPage {
    struct Row: Equatable {
        let name: String
        let note: String
    }

    /// 1596 picture pixels to 3024 of the display, as on a 14-inch MacBook Pro.
    static let scale = 19.0 / 36
    static let rowHeight = 40
    private static let (deviceWidth, deviceHeight) = (576, 360)
    static let (width, height) = (304, 190)

    let rows: [Row]
    /// How far the list is scrolled, in pixels of the display.
    var scroll = 0
    /// Fixed at the left, whatever the list does.
    var sidebar: [String] = []
    var background = 1.0
    var ink = 0.1
    /// Scaled down quickly instead of well.
    var isRough = false

    static func display(id: CGDirectDisplayID = 1) -> LiveDisplay {
        LiveDisplay(
            id: id, pixelWidth: width, pixelHeight: height,
            frame: CGRect(x: 0, y: 0, width: Double(deviceWidth) / 2, height: Double(deviceHeight) / 2)
        )
    }

    /// The box around a row's name, in picture pixels. Nil if it cannot be seen whole.
    func name(ofRow index: Int) -> PixelRect? {
        let top = Double(index * Self.rowHeight - scroll + 4) * Self.scale
        let box = PixelRect(x: Int(160 * Self.scale), y: Int(top.rounded()), width: 64, height: 16)
        return PixelRect(x: 0, y: 0, width: Self.width, height: Self.height).contains(box) ? box : nil
    }

    func picture() throws -> GrayImage {
        let space = CGColorSpaceCreateDeviceGray()
        let page = try XCTUnwrap(Self.context(Self.deviceWidth, Self.deviceHeight, space))
        page.setFillColor(gray: background, alpha: 1)
        page.fill(CGRect(x: 0, y: 0, width: Self.deviceWidth, height: Self.deviceHeight))
        for (index, row) in rows.enumerated() {
            let top = index * Self.rowHeight - scroll
            guard (-Self.rowHeight...Self.deviceHeight).contains(top) else { continue }
            write(row.name, x: 170, top: top, on: page)
            write(row.note, x: 380, top: top, on: page)
            page.setFillColor(gray: background * 0.88, alpha: 1)
            page.fill(CGRect(x: 160, y: Self.deviceHeight - top - Self.rowHeight, width: 400, height: 2))
        }
        for (index, title) in sidebar.enumerated() { write(title, x: 12, top: index * 44 + 10, on: page) }
        let small = try XCTUnwrap(Self.context(Self.width, Self.height, space))
        small.interpolationQuality = isRough ? .low : .medium
        small.draw(try XCTUnwrap(page.makeImage()), in: CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
        let bytes = try XCTUnwrap(small.data).assumingMemoryBound(to: UInt8.self)
        let buffer = UnsafeBufferPointer(start: bytes, count: Self.width * Self.height)
        return try XCTUnwrap(GrayImage(width: Self.width, height: Self.height, bytes: Array(buffer)))
    }

    private func write(_ text: String, x: Int, top: Int, on page: CGContext) {
        let attributes = [
            kCTFontAttributeName: CTFontCreateWithName("Helvetica" as CFString, 26, nil),
            kCTForegroundColorAttributeName: CGColor(gray: ink, alpha: 1),
        ] as CFDictionary
        guard let string = CFAttributedStringCreate(nil, text as CFString, attributes) else { return }
        page.textPosition = CGPoint(x: x, y: Self.deviceHeight - top - 29)
        CTLineDraw(CTLineCreateWithAttributedString(string), page)
    }

    private static func context(_ width: Int, _ height: Int, _ space: CGColorSpace) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: space, bitmapInfo: 0
        )
    }
}

/// The same "random" numbers every time.
struct MadeUpChance: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
