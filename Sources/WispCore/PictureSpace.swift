import CoreGraphics

/// Finds a place on the desktop in the picture of its display. The way back is `CoordinateMapper.globalPoint`.
public enum PictureSpace {
    /// The part of a desktop area that is on this display, in points from the display's top left corner, with y pointing down.
    /// Nil when none of it is.
    public static func part(of area: CGRect, on displayFrame: CGRect) -> CGRect? {
        let shown = area.intersection(displayFrame)
        guard !shown.isNull, shown.width > 0, shown.height > 0 else { return nil }
        return CGRect(x: shown.minX - displayFrame.minX, y: displayFrame.maxY - shown.maxY, width: shown.width, height: shown.height)
    }

    /// The same area in the pixels of a picture of the whole display.
    public static func pixels(of area: CGRect, image: PixelSize, displayFrame: CGRect) -> CGRect? {
        part(of: area, on: displayFrame).map { part in
            let (across, down) = (CGFloat(image.width) / displayFrame.width, CGFloat(image.height) / displayFrame.height)
            return CGRect(x: part.minX * across, y: part.minY * down, width: part.width * across, height: part.height * down)
        }
    }
}
