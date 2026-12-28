import CoreGraphics
import Foundation
import ImageIO

/// Where a picture of the screen has something to read and where it is empty, so that labels can stay off the words.
///
/// It is made from the screenshot that the question was asked with. It keeps no picture, only a count of the edges in it and one color for
/// each patch of 8 points, in which nothing can be read, and never leaves the process. Making one takes a few milliseconds, so do it off the main thread, once per screenshot.
public struct ScreenTexture: Equatable, Sendable {
    /// Compared by identity: the same picture gives the same labels.
    private final class Grid: Sendable {
        let columns: Int
        let rows: Int
        /// The number of edges above and to the left of each point, with a row and a column of zeros first.
        let sums: [Int32]
        let patches: [InkColor]
        let patchColumns: Int

        init(columns: Int, rows: Int, sums: [Int32], patches: [InkColor], patchColumns: Int) {
            self.columns = columns
            self.rows = rows
            self.sums = sums
            self.patches = patches
            self.patchColumns = patchColumns
        }
    }

    /// One cell for each point, up to the largest screen of an Apple computer. With fewer, the gaps between lines and words get lost.
    private static let longestSide: CGFloat = 3100
    /// How much two neighbors differ, of 255, when there is an edge between them. Low enough for gray text.
    private static let threshold: Int32 = 20
    private static let patch: CGFloat = 8

    private let grid: Grid
    /// Points to cells.
    private let scale: CGFloat

    /// - Parameter size: The size of the screen in points.
    public init?(_ image: CGImage, size: CGSize) {
        guard size.width >= 1, size.height >= 1, size.width.isFinite, size.height.isFinite else { return nil }
        scale = min(1, Self.longestSide / max(size.width, size.height))
        let (columns, rows) = (Int((size.width * scale).rounded(.up)), Int((size.height * scale).rounded(.up)))
        guard let gray = Self.grayPixels(of: image, columns: columns, rows: rows) else { return nil }
        let (across, down) = (max(1, Int((size.width / Self.patch).rounded(.up))), max(1, Int((size.height / Self.patch).rounded(.up))))
        grid = Grid(
            columns: columns, rows: rows, sums: Self.sums(gray, columns: columns, rows: rows),
            patches: Self.colors(of: image, columns: across, rows: down) ?? [], patchColumns: across
        )
    }

    /// From the bytes of a picture file, such as the JPEG that goes to Claude.
    public init?(data: Data, size: CGSize) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        self.init(image, size: size)
    }

    public static func == (first: ScreenTexture, second: ScreenTexture) -> Bool { first.grid === second.grid }

    /// How many edges a rectangle covers, about one for each point along the strokes of a letter.
    public func edges(in rect: CGRect) -> CGFloat {
        guard !rect.isNull, !rect.isInfinite else { return 0 }
        /// Never none: on a larger screen, a row of one point can lie between two cells.
        func cells(_ from: CGFloat, _ to: CGFloat, _ limit: Int) -> (Int, Int) {
            let first = Int((from * scale).rounded()), end = to > from ? max(first + 1, Int((to * scale).rounded())) : first
            return (max(0, min(limit, first)), max(0, min(limit, end)))
        }
        let (left, right) = cells(rect.minX, rect.maxX, grid.columns), (top, bottom) = cells(rect.minY, rect.maxY, grid.rows)
        guard right > left, bottom > top else { return 0 }
        let width = grid.columns + 1
        let count = grid.sums[bottom * width + right] - grid.sums[top * width + right] - grid.sums[bottom * width + left] + grid.sums[top * width + left]
        return CGFloat(count) / (scale * scale)
    }

    /// Whether the same thing stands there in both pictures, at the same place. Two pictures of one page differ by a hair.
    public func isSame(as other: ScreenTexture, in rect: CGRect) -> Bool {
        guard !rect.isNull, !rect.isInfinite, rect.width < 10_000, rect.height < 10_000 else { return true }
        var (change, all): (CGFloat, CGFloat) = (0, 0)
        for y in stride(from: rect.minY, to: rect.maxY, by: Self.part) {
            for x in stride(from: rect.minX, to: rect.maxX, by: Self.part) {
                let part = CGRect(x: x, y: y, width: min(Self.part, rect.maxX - x), height: min(Self.part, rect.maxY - y)), (one, two) = (edges(in: part), other.edges(in: part))
                (change, all) = (change + abs(one - two), all + max(one, two))
            }
        }
        return change <= max(all * Self.usualChange, Self.leastChange)
    }

    /// Small enough that a line of text that has moved by its own height is another one there.
    private static let part: CGFloat = 12
    /// How much of the edges may be different, and how many always may: a cursor, or the light under the pointer.
    private static let (usualChange, leastChange): (CGFloat, CGFloat) = (0.35, 60)

    /// About the color of the screen around a place.
    func color(at point: CGPoint) -> InkColor? {
        guard point.x >= 0, point.y >= 0, !grid.patches.isEmpty else { return nil }
        let (column, row) = (Int(point.x / Self.patch), Int(point.y / Self.patch))
        let index = row * grid.patchColumns + column
        return column < grid.patchColumns && index < grid.patches.count ? grid.patches[index] : nil
    }

    /// The colors under an area, from places spread evenly over it.
    func colors(in area: CGRect) -> [InkColor] {
        let steps = 6
        return (0 ..< steps * steps).compactMap { index in
            let (across, down) = (CGFloat(index % steps) + 0.5, CGFloat(index / steps) + 0.5)
            return color(at: CGPoint(x: area.minX + area.width * across / CGFloat(steps), y: area.minY + area.height * down / CGFloat(steps)))
        }
    }

    private static func colors(of image: CGImage, columns: Int, rows: Int) -> [InkColor]? {
        var pixels = [UInt8](repeating: 0, count: columns * rows * 4)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
                data: bytes.baseAddress, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        guard isDrawn else { return nil }
        return (0 ..< columns * rows).map { index in
            func part(_ offset: Int) -> Double { Double(pixels[index * 4 + offset]) / 255 }
            return InkColor(red: part(0), green: part(1), blue: part(2))
        }
    }

    private static func grayPixels(of image: CGImage, columns: Int, rows: Int) -> [UInt8]? {
        var pixels = [UInt8](repeating: 0, count: columns * rows)
        let isDrawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(
                data: bytes.baseAddress, width: columns, height: rows, bitsPerComponent: 8, bytesPerRow: columns,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: columns, height: rows))
            return true
        }
        return isDrawn ? pixels : nil
    }

    private static func sums(_ pixels: [UInt8], columns: Int, rows: Int) -> [Int32] {
        let width = columns + 1
        var sums = [Int32](repeating: 0, count: width * (rows + 1))
        pixels.withUnsafeBufferPointer { pixels in
            sums.withUnsafeMutableBufferPointer { sums in
                for row in 0 ..< rows {
                    var line: Int32 = 0
                    let (here, below) = (row * columns, min(row + 1, rows - 1) * columns)
                    for column in 0 ..< columns {
                        let pixel = Int32(pixels[here + column])
                        let across = abs(pixel - Int32(pixels[here + min(column + 1, columns - 1)]))
                        let down = abs(pixel - Int32(pixels[below + column]))
                        line += max(across, down) > threshold ? 1 : 0
                        sums[(row + 1) * width + column + 1] = sums[row * width + column + 1] + line
                    }
                }
            }
        }
        return sums
    }
}
