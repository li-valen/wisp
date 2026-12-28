import SwiftUI
import XCTest

extension View {
    /// How it looks in light or dark mode, as bytes that can be compared one by one. Core Graphics draws the same thing the same way each time.
    /// `ImageRenderer.cgImage` does not: its first pictures in a process differ from the later ones by 1 or 2 of 255, without any other look.
    @MainActor
    func pixels(in scheme: ColorScheme) throws -> Data {
        var pixels: Data?
        ImageRenderer(content: environment(\.colorScheme, scheme)).render { size, draw in
            let (width, height) = (Int(size.width.rounded(.up)), Int(size.height.rounded(.up)))
            guard let space = CGColorSpace(name: CGColorSpace.sRGB), let page = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            draw(page)
            pixels = page.makeImage()?.dataProvider?.data as Data?
        }
        return try XCTUnwrap(pixels)
    }
}
