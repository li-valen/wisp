import LiveWatchCore

/// Boxes around the words in a picture, without reading them: whatever differs from the color that is there most, and inside of full boxes once more, as for
/// the numbers on tiles.
enum WordBoxes {
    private static let heights = 9...130

    static func find(in picture: ColorPicture, _ area: PixelRect, isInside: Bool = false) -> [PixelRect] {
        guard let area = area.intersection(picture.frame) else { return [] }
        let ground = mostlyThere(picture, area), letter = 150
        let parts = PartMask(area, step: 1) { y, cells in
            var pixel = picture.pixel(area.x, y)
            for column in 0..<area.width {
                cells[column] = abs(Int(pixel[2]) - ground.red) + abs(Int(pixel[1]) - ground.green) + abs(Int(pixel[0]) - ground.blue) > letter
                pixel += 4
            }
        }.parts()
        var (letters, inner): ([PixelRect], [PixelRect]) = ([], [])
        for part in parts {
            if isLetter(part) {
                letters.append(part.box)
            } else if !isInside, part.box.width > 20, part.box.height > 14, part.count * 2 > part.box.area, part.box.area < area.area / 2 {
                inner += find(in: picture, part.box.padded(by: -3), isInside: true)
            }
        }
        return words(of: letters) + inner
    }

    /// Neither a full box nor an empty frame.
    private static func isLetter(_ part: PicturePart) -> Bool {
        let box = part.box
        guard heights.contains(box.height), box.width <= box.height * 2, box.width >= 2, part.count >= 14 else { return false }
        guard box.height > 24, box.width > 24 else { return true }
        return part.count * 100 <= box.area * 82 && part.count * 100 >= box.area * 22
    }

    private static func words(of letters: [PixelRect]) -> [PixelRect] {
        letters.sorted { $0.x < $1.x }.reduce(into: []) { words, letter in
            let before = words.lastIndex { word in
                let shared = min(word.maxY, letter.maxY) - max(word.y, letter.y)
                return shared > min(word.height, letter.height) / 2 && letter.x - word.maxX < max(word.height, letter.height) * 2 / 5
            }
            if let before { words[before] = words[before].union(letter) } else { words.append(letter) }
        }
    }

    private static func mostlyThere(_ picture: ColorPicture, _ area: PixelRect) -> PixelColor {
        var counts = [Int](repeating: 0, count: 4_096)
        for y in stride(from: area.y, to: area.maxY, by: 4) {
            var pixel = picture.pixel(area.x, y)
            for _ in stride(from: 0, to: area.width - 3, by: 4) {
                counts[Int(pixel[2] >> 4) << 8 | Int(pixel[1] >> 4) << 4 | Int(pixel[0] >> 4)] += 1
                pixel += 16
            }
        }
        let most = counts.indices.max { counts[$0] < counts[$1] } ?? 0
        return PixelColor(red: (most >> 8) * 16 + 8, green: (most >> 4 & 15) * 16 + 8, blue: (most & 15) * 16 + 8)
    }

    /// Whether anything stands out from the ground there, however small it is. What comes in slowly does not at first.
    static func canBeSeen(_ picture: ColorPicture, in box: PixelRect) -> Bool {
        guard let part = box.intersection(picture.frame) else { return false }
        let ground = mostlyThere(picture, part), enough = 20
        var count = 0
        for y in part.y..<part.maxY {
            for x in part.x..<part.maxX where picture.color(x, y).distance(to: ground) > 150 {
                count += 1
                if count >= enough { return true }
            }
        }
        return false
    }

    /// Whether there is something in the middle of a box, and not only one color: a number that the page names has to be seen there as well.
    static func hasInk(_ picture: ColorPicture, in box: PixelRect) -> Bool {
        let inner = PixelRect(x: box.x + box.width * 15 / 100, y: box.y + box.height * 15 / 100, width: box.width * 7 / 10, height: box.height * 7 / 10)
        guard let part = inner.intersection(picture.frame) else { return false }
        let ground = mostlyThere(picture, part), step = max(1, min(part.width, part.height) / 24)
        var count = 0, all = 0
        for y in stride(from: part.y, to: part.maxY, by: step) {
            for x in stride(from: part.x, to: part.maxX, by: step) {
                all += 1
                if picture.color(x, y).distance(to: ground) > 90 { count += 1 }
            }
        }
        return count * 100 >= all * 2
    }
}
