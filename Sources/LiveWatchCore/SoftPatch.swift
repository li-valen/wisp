/// A part of a picture, slightly blurred: each pixel is mixed with its eight neighbours. `area` says where it belongs.
struct SoftPatch: Sendable {
    let area: PixelRect
    let bytes: [UInt8]

    /// `part` is in pixels of the image. The image's top left pixel belongs at `corner`. Nil if the part is outside.
    init?(_ image: GrayImage, part: PixelRect, at corner: PatchMove = .still) {
        guard let part = image.bounds.intersection(part) else { return nil }
        area = corner.applied(to: part)
        bytes = Self.blurred(image, part)
    }

    /// The blurred pixels as a picture of their own.
    var image: GrayImage? { GrayImage(width: area.width, height: area.height, bytes: bytes) }

    /// Whether every pixel there has a neighbour on each side.
    func canCompare(_ place: PixelRect) -> Bool {
        place.x > area.x && place.y > area.y && place.maxX < area.maxX && place.maxY < area.maxY
    }

    func index(x: Int, y: Int) -> Int { (y - area.y) * area.width + x - area.x }

    /// From the darkest to the lightest pixel.
    func contrast(in place: PixelRect) -> UInt8 {
        var (low, high) = (UInt8.max, UInt8.min)
        for y in place.y..<place.maxY {
            let start = index(x: place.x, y: y)
            for pixel in bytes[start..<(start + place.width)] { (low, high) = (min(low, pixel), max(high, pixel)) }
        }
        return high - min(low, high)
    }

    private static func blurred(_ image: GrayImage, _ part: PixelRect) -> [UInt8] {
        let (width, height) = (part.width, part.height)
        return image.bytes.withUnsafeBufferPointer { source in
            // Rows as buffers of their own: adding to an index in the inner loop would keep it from being vectorized.
            let row = { (y: Int) in
                let start = (part.y + min(max(y, 0), height - 1)) * image.width + part.x
                return UnsafeBufferPointer(rebasing: source[start..<(start + width)])
            }
            return [UInt8](unsafeUninitializedCapacity: width * height) { target, count in
                // Each row first mixed with the ones above and below. One more at either end repeats the edge.
                var mixed = [UInt16](repeating: 0, count: width + 2)
                mixed.withUnsafeMutableBufferPointer { mixed in
                    let (left, middle) = (UnsafeMutableBufferPointer(rebasing: mixed[..<width]), mixed[1...width])
                    let inner = UnsafeMutableBufferPointer(rebasing: middle)
                    let right = UnsafeBufferPointer(rebasing: mixed[2...])
                    for y in 0..<height {
                        let (above, own, below) = (row(y - 1), row(y), row(y + 1))
                        for x in 0..<width { inner[x] = UInt16(above[x]) &+ 2 &* UInt16(own[x]) &+ UInt16(below[x]) }
                        (mixed[0], mixed[width + 1]) = (inner[0], inner[width - 1])
                        let line = UnsafeMutableBufferPointer(rebasing: target[(y * width)..<((y + 1) * width)])
                        for x in 0..<width {
                            line[x] = UInt8(truncatingIfNeeded: (left[x] &+ 2 &* inner[x] &+ right[x] &+ 8) >> 4)
                        }
                    }
                }
                count = width * height
            }
        }
    }
}

/// What it takes to work out a shift by less than a pixel: where the pictures get lighter, and by how much they differ there.
struct PatchSlopes {
    private var (across, down, both) = (0, 0, 0)
    private var (differenceAcross, differenceDown) = (0, 0)
    private var pixels = 0

    init() {}

    fileprivate init(across: Int32, down: Int32, both: Int32, _ differenceAcross: Int32, _ differenceDown: Int32, pixels: Int) {
        (self.across, self.down, self.both) = (Int(across), Int(down), Int(both))
        (self.differenceAcross, self.differenceDown) = (Int(differenceAcross), Int(differenceDown))
        self.pixels = pixels
    }

    mutating func add(_ other: PatchSlopes) {
        across += other.across
        down += other.down
        both += other.both
        differenceAcross += other.differenceAcross
        differenceDown += other.differenceDown
        pixels += other.pixels
    }

    /// The shift that explains most of the difference (least squares). A plain area gives none.
    var rest: (right: Float, down: Float) {
        // Slopes were added up four times too large. The little extra keeps an area without any from giving nonsense.
        let extra = 16 * Double(max(pixels, 1))
        let (a, b, c) = (Double(across) + extra, Double(both), Double(down) + extra)
        let (e, f) = (4 * Double(differenceAcross), 4 * Double(differenceDown))
        let determinant = a * c - b * b
        return (Float((e * c - f * b) / determinant), Float((f * a - e * b) / determinant))
    }
}

extension SoftPatch {
    /// For one cell. The sums of a cell of 8 x 8 pixels fit into 32 bits, with room to spare.
    func slopes(_ cell: PixelRect, to new: SoftPatch, moved move: PatchMove) -> PatchSlopes {
        var (across, down, both, differenceAcross, differenceDown) = (Int32(0), Int32(0), Int32(0), Int32(0), Int32(0))
        eachPixel(of: cell, and: new, moved: move) { difference, slopeAcross, slopeDown in
            across &+= slopeAcross &* slopeAcross
            down &+= slopeDown &* slopeDown
            both &+= slopeAcross &* slopeDown
            differenceAcross &+= slopeAcross &* difference
            differenceDown &+= slopeDown &* difference
        }
        return PatchSlopes(across: across, down: down, both: both, differenceAcross, differenceDown, pixels: cell.area)
    }

    /// The mean difference of a pixel, without what the shift explains.
    func difference(
        _ cell: PixelRect, to new: SoftPatch, moved move: PatchMove, rest: (right: Float, down: Float)
    ) -> Float {
        let one: Float = 256
        // Slopes are four times too large here as well. Something that has moved right is darker where it gets lighter.
        let (right, below) = (Int32(rest.right * one / 4), Int32(rest.down * one / 4))
        var sum = Int32(0)
        eachPixel(of: cell, and: new, moved: move) { difference, slopeAcross, slopeDown in
            sum &+= abs(difference &* Int32(one) &- slopeAcross &* right &- slopeDown &* below)
        }
        return Float(sum) / one / Float(max(cell.area, 1))
    }

    /// The difference, and the slopes of both pictures together. The cell must be comparable in both.
    @inline(__always)
    private func eachPixel(
        of cell: PixelRect, and new: SoftPatch, moved move: PatchMove, _ body: (Int32, Int32, Int32) -> Void
    ) {
        let (oldWidth, newWidth) = (area.width, new.area.width)
        bytes.withUnsafeBufferPointer { old in
            new.bytes.withUnsafeBufferPointer { now in
                for y in cell.y..<cell.maxY {
                    let from = index(x: cell.x, y: y)
                    let to = new.index(x: cell.x + move.right, y: y + move.down)
                    for x in 0..<cell.width {
                        let (i, j) = (from + x, to + x)
                        let across = Int32(old[i + 1]) &- Int32(old[i - 1]) &+ Int32(now[j + 1]) &- Int32(now[j - 1])
                        let down = Int32(old[i + oldWidth]) &- Int32(old[i - oldWidth])
                            &+ Int32(now[j + newWidth]) &- Int32(now[j - newWidth])
                        body(Int32(now[j]) &- Int32(old[i]), across, down)
                    }
                }
            }
        }
    }
}
