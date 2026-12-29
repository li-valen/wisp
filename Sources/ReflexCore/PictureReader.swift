import CoreGraphics
import LiveWatchCore

/// Finds text in an image. `Vision` does it in the app.
public protocol TextRecognizing: Sendable {
    /// - Parameter isFast: Much quicker, and only good for a few letters that were cut out.
    /// - Returns: The texts with their boxes in pixels from the top left corner: whole lines, or single words when it is fast.
    func texts(in image: CGImage, isFast: Bool) -> [(text: String, box: CGRect)]
}

/// Reads numbers in some 9 ms for forty of them: each is cut out and put on a sheet with room around it, which the fast recognizer reads in one go. In the whole
/// picture it finds none.
public struct PictureReader: PictureReading {
    private let recognizer: any TextRecognizing

    public init(_ recognizer: any TextRecognizing) { self.recognizer = recognizer }

    public func lines(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords] {
        guard let area = area.intersection(picture.frame), area.width > 20, area.height > 10, let image = picture.image(of: area) else { return [] }
        return recognizer.texts(in: image, isFast: false).map { found in
            let box = PixelRect(
                x: area.x + Int(found.box.minX), y: area.y + Int(found.box.minY), width: Int(found.box.width.rounded(.up)), height: Int(found.box.height.rounded(.up))
            )
            return SeenWords(found.text, box)
        }
    }

    public func numbers(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords] {
        let boxes = WordBoxes.find(in: picture, area).filter { $0.height >= 12 && $0.width <= $0.height * 4 }
        guard let sheet = NumberSheet(boxes), let image = sheet.image(of: picture) else { return [] }
        let read = sheet.sorting(recognizer.texts(in: image, isFast: true))
        return zip(boxes, read).compactMap { box, text in
            if let text, case let seen = SeenWords(text, box), seen.number != nil { return seen }
            return alone(picture, box, in: area)
        }
    }

    /// What the sheet did not give is looked at once more by itself.
    private func alone(_ picture: ColorPicture, _ box: PixelRect, in area: PixelRect) -> SeenWords? {
        guard let part = box.padded(by: 9).intersection(area), let image = picture.image(of: part) else { return nil }
        for isFast in [true, false] {
            if let text = recognizer.texts(in: image, isFast: isFast).first?.text, case let seen = SeenWords(text, box), seen.number != nil { return seen }
        }
        return nil
    }
}

/// Where each box goes on a sheet of equal cells, and which text came out of which cell.
struct NumberSheet {
    private static let most = 120, widest = 1_500, columns = 10
    private let boxes: [PixelRect]
    private let cell: (width: Int, height: Int)
    private let across: Int, down: Int

    /// Nil if there is nothing to read, or more than any board has.
    init?(_ boxes: [PixelRect]) {
        guard let width = boxes.map(\.width).max(), let height = boxes.map(\.height).max(), boxes.count <= Self.most else { return nil }
        self.boxes = boxes
        cell = (width + 44, height + 36)
        across = max(1, min(Self.columns, Self.widest / cell.width))
        down = (boxes.count + across - 1) / across
    }

    private func place(_ index: Int) -> CGRect {
        CGRect(x: index % across * cell.width, y: index / across * cell.height, width: cell.width, height: cell.height)
    }

    func image(of picture: ColorPicture) -> CGImage? {
        let (width, height) = (across * cell.width, down * cell.height)
        guard let first = boxes.first, let context = ColorPicture.context(nil, width, height, stride: 0) else { return nil }
        let ground = picture.color(max(first.x - 2, picture.frame.x), first.y)
        context.setFillColor(red: Double(ground.red) / 255, green: Double(ground.green) / 255, blue: Double(ground.blue) / 255, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (index, box) in boxes.enumerated() {
            guard let part = box.padded(by: 3).intersection(picture.frame), let image = picture.image(of: part) else { continue }
            let place = place(index)
            // Core Graphics counts from the bottom.
            context.draw(image, in: CGRect(
                x: Int(place.midX) - part.width / 2, y: height - Int(place.midY) - part.height / 2, width: part.width, height: part.height
            ))
        }
        return context.makeImage()
    }

    /// One text for each box, or nil where there is none or more than one.
    func sorting(_ texts: [(text: String, box: CGRect)]) -> [String?] {
        boxes.indices.map { index in
            let here = texts.filter { place(index).contains(CGPoint(x: $0.box.midX, y: $0.box.midY)) }
            return here.count == 1 ? here[0].text : nil
        }
    }
}
