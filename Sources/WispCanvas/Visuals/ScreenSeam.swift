import CoreGraphics

public extension ScreenTexture {
    /// How much there is to read under a rectangle, in points of the screen, so that a note can keep off it.
    func reading(in area: CGRect) -> CGFloat { edges(in: area) }
}
