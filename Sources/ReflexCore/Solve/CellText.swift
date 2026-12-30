import CoreGraphics
import CoreText
import Foundation
import LiveWatchCore

extension PictureReading {
    public func cells(_ picture: ColorPicture, _ boxes: [PixelRect]) -> [String?] {
        boxes.map { box in lines(picture, in: box).first?.text }
    }
}

/// Reads the cells of a board: what is written in each is cut out and put on one sheet, as for numbers, and what that does not give is read once more by itself.
extension PictureReader {
    public func cells(_ picture: ColorPicture, _ boxes: [PixelRect]) -> [String?] {
        let inks = boxes.map { box in Self.ink(in: picture, box) }, there = inks.compactMap { $0 }
        guard let sheet = NumberSheet(there), let image = sheet.image(of: picture) else { return inks.map { _ in "" } }
        var read = zip(there, sheet.sorting(recognizer.texts(in: image, isFast: true))).makeIterator()
        return inks.map { ink in
            guard let ink, let (_, fast) = read.next() else { return "" }
            // The slow one is right more often, and there are only a few of them: one for each look.
            let slow = Self.plain(self.alone(picture, ink))
            return slow ?? Self.plain(fast)
        }
    }

    /// Around all that stands out from the ground of the cell, without its rim. Nil if nothing does.
    private static func ink(in picture: ColorPicture, _ box: PixelRect) -> PixelRect? {
        guard let inner = CellLook.inner(box).intersection(picture.frame) else { return nil }
        let ground = CellLook(picture, box).ground
        let parts = PartMask(inner, step: 1) { y, cells in
            for column in 0..<inner.width { cells[column] = picture.color(inner.x + column, y).distance(to: ground) > 110 }
        }.parts().filter { part in
            // Long and at the edge: the frame of the cell, and no letter.
            let box = part.box, isAtEdge = box.x == inner.x || box.y == inner.y || box.maxX == inner.maxX || box.maxY == inner.maxY
            return part.count >= 8 && !(isAtEdge && (box.width * 10 > inner.width * 7 || box.height * 10 > inner.height * 7))
        }
        guard let first = parts.first else { return nil }
        return parts.dropFirst().reduce(first.box) { $0.union($1.box) }
    }

    private static func plain(_ text: String?) -> String? {
        let letters = (text ?? "").filter { $0.isLetter || $0.isNumber }
        return letters.isEmpty || letters.count > 6 ? nil : letters
    }

    /// On a sheet of its own, for the recognizer that takes longer and is right more often. A letter that stands alone is not found, so it is there twice. And before it stands
    /// one that Wisp has drawn: without that 66 is as good as 99.
    private func alone(_ picture: ColorPicture, _ ink: PixelRect) -> String? {
        guard let part = ink.padded(by: 2).intersection(picture.frame), let image = picture.image(of: part) else { return nil }
        let copies = ink.width < ink.height * 6 / 5 ? 2 : 1, scale = max(1, 40 / Double(part.height)), (width, height) = (Double(part.width) * scale, Double(part.height) * scale), room = height
        let size = (width: Int(room * 3 + (width + 3) * Double(copies)), height: Int(height + room * 1.4))
        guard let context = ColorPicture.context(nil, size.width, size.height, stride: 0) else { return nil }
        let look = CellLook(picture, ink.padded(by: max(4, ink.height / 3)))
        context.setFillColor(look.ground.drawn)
        context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
        context.interpolationQuality = .high
        let bottom = room * 0.7, mark = Self.mark(height * Double(ink.height) / Double(part.height), look.inkColor.drawn), box = CTLineGetBoundsWithOptions(mark, .useGlyphPathBounds)
        context.textPosition = CGPoint(x: room - box.maxX - 4, y: bottom + 2 * scale)
        CTLineDraw(mark, context)
        for copy in 0..<copies { context.draw(image, in: CGRect(x: room + Double(copy) * (width + 3), y: bottom, width: width, height: height)) }
        guard let sheet = context.makeImage(), let found = recognizer.texts(in: sheet, isFast: false).first?.text.filter({ !$0.isWhitespace }), found.hasPrefix(Self.first) else { return nil }
        let text = found.dropFirst(Self.first.count)
        guard copies == 2 else { return String(text) }
        return text.count % 2 == 0 && text.prefix(text.count / 2) == text.suffix(text.count / 2) ? String(text.prefix(text.count / 2)) : nil
    }

    private static let first = "4"

    /// Digits of most typefaces are 0.72 of its size.
    private static func mark(_ height: Double, _ color: CGColor) -> CTLine {
        let facts: [NSAttributedString.Key: Any] = [
            .init(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica-Bold" as CFString, height / 0.72, nil), .init(kCTForegroundColorAttributeName as String): color,
        ]
        return CTLineCreateWithAttributedString(NSAttributedString(string: first, attributes: facts))
    }
}

private extension PixelColor {
    var drawn: CGColor { CGColor(srgbRed: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, alpha: 1) }
}
