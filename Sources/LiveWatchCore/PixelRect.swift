/// A rectangle of whole pixels in the picture of one display, counted from the picture's top left corner.
public struct PixelRect: Hashable, Sendable {
    public let x: Int
    public let y: Int
    /// Never negative.
    public let width: Int
    public let height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = max(width, 0)
        self.height = max(height, 0)
    }

    /// The first pixel past the right edge.
    public var maxX: Int { x + width }
    /// The first pixel past the bottom edge.
    public var maxY: Int { y + height }
    public var area: Int { width * height }
    public var isEmpty: Bool { area == 0 }

    public func contains(x: Int, y: Int) -> Bool {
        (self.x..<maxX).contains(x) && (self.y..<maxY).contains(y)
    }

    /// An empty rectangle lies in none.
    public func contains(_ other: PixelRect) -> Bool {
        intersection(other) == other
    }

    /// Nil when they share no pixel. Rectangles that only touch share none.
    public func intersection(_ other: PixelRect) -> PixelRect? {
        let (left, top) = (max(x, other.x), max(y, other.y))
        let (right, bottom) = (min(maxX, other.maxX), min(maxY, other.maxY))
        guard left < right, top < bottom else { return nil }
        return PixelRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// The smallest rectangle around both. An empty one adds nothing.
    public func union(_ other: PixelRect) -> PixelRect {
        if isEmpty { return other }
        if other.isEmpty { return self }
        let (left, top) = (min(x, other.x), min(y, other.y))
        return PixelRect(
            x: left, y: top, width: max(maxX, other.maxX) - left, height: max(maxY, other.maxY) - top
        )
    }

    /// Grown by that much on every side. Cut it to the picture afterwards.
    public func padded(by margin: Int) -> PixelRect {
        PixelRect(x: x - margin, y: y - margin, width: width + 2 * margin, height: height + 2 * margin)
    }
}
