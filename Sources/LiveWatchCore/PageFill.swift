/// Whether there is something to see in a part of a picture, or as good as nothing, as on a page that has not loaded yet.
enum PageFill {
    /// Small squares are looked at one by one. A letter, a line or an edge shows in the one that it is in.
    private static let side = 16
    /// How far the shades of one have to be apart to count.
    private static let contrast = 24
    /// A title, an address and a mark that says "loading" fill less than this part of a page.
    private static let leastPart = 0.04

    static func isBlank(_ picture: GrayImage, in areas: [PixelRect]) -> Bool {
        let squares = areas.compactMap(picture.bounds.intersection).flatMap(squares)
        guard !squares.isEmpty else { return true }
        let filled = picture.bytes.withUnsafeBufferPointer { bytes in squares.filter { isFilled($0, bytes, width: picture.width) }.count }
        return Double(filled) < Double(squares.count) * leastPart
    }

    private static func squares(of area: PixelRect) -> [PixelRect] {
        stride(from: area.y, to: area.maxY, by: side).flatMap { y in
            stride(from: area.x, to: area.maxX, by: side).map { x in
                PixelRect(x: x, y: y, width: min(side, area.maxX - x), height: min(side, area.maxY - y))
            }
        }
    }

    private static func isFilled(_ square: PixelRect, _ bytes: UnsafeBufferPointer<UInt8>, width: Int) -> Bool {
        var (darkest, lightest) = (UInt8.max, UInt8.min)
        for y in square.y..<square.maxY {
            for x in square.x..<square.maxX {
                let shade = bytes[y * width + x]
                (darkest, lightest) = (min(darkest, shade), max(lightest, shade))
            }
        }
        return Int(lightest) - Int(darkest) >= contrast
    }
}
