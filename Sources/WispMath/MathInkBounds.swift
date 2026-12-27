import CoreGraphics

extension MathLayout {
    /// Pixels for one em. Enough for a ring, which only has to look even.
    private static let detail: CGFloat = 40
    private static let margin: CGFloat = 0.3

    /// Where the ink really is, in em. Slanted letters reach out of the box that type is measured in, so what is drawn around
    /// a formula should start from here. Takes a small picture of it, some tenths of a millisecond, so it is not for every line.
    public func inkBounds() -> CGRect? {
        let (left, bottom) = (-Self.margin, -descent - Self.margin)
        let (wide, tall) = (Int((width + Self.margin * 2) * Self.detail) + 1, Int((ascent + descent + Self.margin * 2) * Self.detail) + 1)
        guard wide < 8_000, tall < 4_000, let cg = CGContext(
            data: nil, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
        ), let data = cg.data else { return nil }
        cg.scaleBy(x: Self.detail, y: Self.detail)
        cg.translateBy(x: -left, y: -bottom)
        draw(in: cg, .black, weight: MathRenderer.displayWeight)
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        func isInked(_ x: Int, _ y: Int) -> Bool { bytes[y * wide + x] > 60 }
        // Rows are stored from the top down.
        let rows = (0 ..< tall).filter { y in (0 ..< wide).contains { isInked($0, y) } }
        guard let first = rows.first, let last = rows.last else { return nil }
        let start = (0 ..< wide).first { x in rows.contains { isInked(x, $0) } } ?? 0
        let end = (0 ..< wide).last { x in rows.contains { isInked(x, $0) } } ?? 0
        return CGRect(
            x: left + CGFloat(start) / Self.detail, y: bottom + CGFloat(tall - 1 - last) / Self.detail,
            width: CGFloat(end - start + 1) / Self.detail, height: CGFloat(last - first + 1) / Self.detail
        )
    }
}
