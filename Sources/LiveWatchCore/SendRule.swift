/// How much of a display Claude has to see again. Plain numbers, nothing is looked at here.
enum SendRule {
    /// What is new is easier to understand with a little around it.
    static let margin = 40
    /// Ten by seven of the squares of 28 pixels in which Claude reads a picture.
    static let smallestWidth = 280
    static let smallestHeight = 196
    /// More than that is sent as a whole picture.
    static let mostNewPercent = 40
    /// After that many parts Claude gets a whole picture again, so that it need not put together too many.
    static let partsInARow = 4

    /// `areas` is what differs from what Claude has. `hasNumber` is false when there is no screen number left for a part.
    static func need(
        new areas: [PixelRect], in picture: PixelRect, partsSinceWhole: Int, hasNumber: Bool
    ) -> PictureNeed {
        guard let first = areas.first else { return .nothing }
        guard hasNumber, partsSinceWhole < partsInARow else { return .whole }
        // The box, not the sum of the areas: with a new clock at the top and a new letter at the bottom, a "part" would be
        // almost everything, and cost as much as a whole picture.
        let box = areas.dropFirst().reduce(first) { $0.union($1) }
        guard box.area * 100 <= picture.area * mostNewPercent else { return .whole }
        let part = part(around: box, in: picture)
        return part == picture ? .whole : .part(part)
    }

    /// With the margin, at least of the smallest size, and inside the picture: at an edge it moves rather than shrinks.
    private static func part(around box: PixelRect, in picture: PixelRect) -> PixelRect {
        guard let seen = box.padded(by: margin).intersection(picture) else { return picture }
        let width = min(max(seen.width, smallestWidth), picture.width)
        let height = min(max(seen.height, smallestHeight), picture.height)
        let left = seen.x - (width - seen.width) / 2
        let top = seen.y - (height - seen.height) / 2
        return PixelRect(
            x: min(max(left, picture.x), picture.maxX - width), y: min(max(top, picture.y), picture.maxY - height),
            width: width, height: height
        )
    }
}
