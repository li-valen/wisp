import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import WispCanvas

/// What is done with the pixels of a screenshot. Nothing here looks at the screen.
enum ShotPicture {
    /// In points: around a window, and less around a small one.
    private static let margins: ClosedRange<CGFloat> = 24...56
    private static let marginShare: CGFloat = 0.12
    private static let corner: CGFloat = 10
    /// Of the margin, so that the shadow ends inside it.
    private static let blur: CGFloat = 0.5, drop: CGFloat = 0.16
    private static let shade: CGFloat = 0.28
    /// How far an edge of a circled part moves out to a clean line, in points.
    private static let reach: CGFloat = 16
    /// How much a color may differ along a clean line, of 255.
    private static let tolerance = 6
    private static let rounds = 3
    private static let pixelsPerPoint = 72.0

    /// In points, on each side.
    static func margin(for size: CGSize) -> CGFloat {
        min(max(min(size.width, size.height) * marginShare, margins.lowerBound), margins.upperBound)
    }

    /// The window on cream paper, with round corners and a soft shadow.
    static func framed(_ window: CGImage, scale: CGFloat) -> CGImage? {
        let size = CGSize(width: window.width, height: window.height)
        let edge = (margin(for: CGSize(width: size.width / scale, height: size.height / scale)) * scale).rounded()
        let (width, height) = (window.width + 2 * Int(edge), window.height + 2 * Int(edge))
        guard let context = context(width, height) else { return nil }
        context.setFillColor(CanvasTheme.brandCream.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let place = CGRect(origin: CGPoint(x: edge, y: edge), size: size)
        let radius = min(corner * scale, size.width / 2, size.height / 2)
        context.setShadow(offset: CGSize(width: 0, height: -edge * drop), blur: edge * blur, color: CanvasTheme.brandPlum.opacity(shade).cgColor)
        // The shadow goes around what is drawn in the layer, with its corners.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.addPath(CGPath(roundedRect: place, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.clip()
        context.draw(window, in: place)
        context.endTransparencyLayer()
        return context.makeImage()
    }

    private static func context(_ width: Int, _ height: Int) -> CGContext? {
        CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    }

    /// The circled part of a picture of a display.
    /// - Parameters:
    ///   - area: In AppKit global coordinates, as `display` is.
    static func part(_ area: CGRect, of picture: CGImage, showing display: CGRect, scale: CGFloat) -> CGImage? {
        let pixels = CGRect(
            x: (area.minX - display.minX) * scale, y: (display.maxY - area.maxY) * scale, width: area.width * scale, height: area.height * scale
        ).integral.intersection(CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        guard !pixels.isEmpty else { return nil }
        return picture.cropping(to: widened(pixels, in: picture, by: Int(reach * scale)))
    }

    /// Each side moves out to the first line that crosses nothing. A side without one stays where it was.
    /// - Parameter area: In whole pixels from the top left corner.
    static func widened(_ area: CGRect, in picture: CGImage, by reach: Int) -> CGRect {
        let bounds = CGRect(x: 0, y: 0, width: picture.width, height: picture.height)
        let around = area.insetBy(dx: CGFloat(-reach), dy: CGFloat(-reach)).intersection(bounds)
        guard let cut = picture.cropping(to: around), let context = context(cut.width, cut.height), let data = context.data else { return area }
        context.draw(cut, in: CGRect(x: 0, y: 0, width: cut.width, height: cut.height))
        let pixels = Pixels(bytes: data.assumingMemoryBound(to: UInt8.self), width: cut.width, height: cut.height)
        let start = area.offsetBy(dx: -around.minX, dy: -around.minY)
        // A side that has moved makes the ones beside it longer, which then may cross something.
        var now = start
        for _ in 0 ..< rounds {
            let next = pixels.cleared(start, along: now)
            if next == now { break }
            now = next
        }
        return now.offsetBy(dx: around.minX, dy: around.minY)
    }

    private struct Pixels {
        let bytes: UnsafeMutablePointer<UInt8>
        let width: Int, height: Int

        /// Each side of `start` moved out to a line that is clean all along `extent`.
        func cleared(_ start: CGRect, along extent: CGRect) -> CGRect {
            let (xs, ys) = (Int(extent.minX)...Int(extent.maxX) - 1, Int(extent.minY)...Int(extent.maxY) - 1)
            let (left, right) = (Int(start.minX), Int(start.maxX) - 1), (top, bottom) = (Int(start.minY), Int(start.maxY) - 1)
            func row(_ y: Int) -> Bool { isClean(xs.map { ($0, y) }) }
            func column(_ x: Int) -> Bool { isClean(ys.map { (x, $0) }) }
            let up = stride(from: top, through: 0, by: -1).first(where: row) ?? top
            let down = (bottom..<height).first(where: row) ?? bottom
            let west = stride(from: left, through: 0, by: -1).first(where: column) ?? left
            let east = (right..<width).first(where: column) ?? right
            return CGRect(x: west, y: up, width: east - west + 1, height: down - up + 1)
        }

        private func isClean(_ line: [(x: Int, y: Int)]) -> Bool {
            guard let first = line.first else { return false }
            let start = (first.y * width + first.x) * 4
            return line.allSatisfy { place in
                let at = (place.y * width + place.x) * 4
                return (0..<3).allSatisfy { abs(Int(bytes[at + $0]) - Int(bytes[start + $0])) <= ShotPicture.tolerance }
            }
        }
    }

    /// With the resolution of the display, so that it opens at the size that it had.
    static func png(_ picture: CGImage, scale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        let resolution = pixelsPerPoint * Double(scale)
        let properties = [kCGImagePropertyDPIWidth: resolution, kCGImagePropertyDPIHeight: resolution] as CFDictionary
        CGImageDestinationAddImage(destination, picture, properties)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
