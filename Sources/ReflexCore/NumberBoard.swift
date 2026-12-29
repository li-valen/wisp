import LiveWatchCore

/// Which of the numbers in a window are the board. Pages have others as well: the level at the top, the strikes, a score.
enum NumberBoard {
    /// How much smaller or larger the digits of one board may be. Some typefaces have digits of two heights.
    private static let play = 0.35, little = 0.12

    /// The largest group of one size that counts 1, 2, 3 and so on. Without one, the largest group of one size.
    static func find(in all: [SeenWords]) -> (numbers: [SeenWords], isRow: Bool) {
        let groups = all.map { one in all.filter { isLike($0, one) } }
        let rows = groups.compactMap(row).max { $0.count < $1.count }
        if let rows { return (rows, true) }
        let height = { (group: [SeenWords]) in group.map(\.box.height).max() ?? 0 }
        return (groups.max { ($0.count, height($0)) < ($1.count, height($1)) } ?? [], false)
    }

    /// Which numbers of a board that was clicked still stand where they stood. None if this is another board: with one of its numbers it may share the place.
    static func left(of done: [SeenWords], in seen: [SeenWords]) -> [SeenWords] {
        let left = done.filter { old in seen.contains { $0.text == old.text && old.box.padded(by: 4).containsMiddle(of: $0.box) } }
        // One more may be there that was only taken for a number, because the first ones are gone.
        return left.count >= max(1, seen.count - 1) ? left : []
    }

    static func isLike(_ one: SeenWords, _ other: SeenWords, by play: Double = play) -> Bool {
        abs(Double(one.box.height - other.box.height)) <= play * Double(max(one.box.height, other.box.height))
    }

    /// The one number that a board lacks is the one that nobody could read. In some typefaces that is every single 1.
    static func missing(in all: [SeenWords], _ unread: [PixelRect]) -> SeenWords? {
        let boxes = unread.map { SeenWords("", $0) }
        for one in all {
            let group = all.filter { isLike($0, one) }, same = boxes.filter { isLike($0, one, by: little) }
            // Beside it there may be a picture or a word that is nearly as large.
            let alike = same.count == 1 ? same : boxes.filter { isLike($0, one) }, numbers = Set(group.compactMap(\.number)), most = group.count + 1
            guard alike.count == 1, group.count > 1, numbers.count == group.count, let gap = (1...most).first(where: { !numbers.contains($0) }) else { continue }
            if numbers.union([gap]) == Set(1...most) { return SeenWords(String(gap), alike[0].box) }
        }
        return nil
    }

    /// 1 to however many, each of them once.
    private static func row(_ group: [SeenWords]) -> [SeenWords]? {
        let sorted = group.sorted { ($0.number ?? 0) < ($1.number ?? 0) }
        return sorted.count > 1 && sorted.compactMap(\.number) == Array(1...sorted.count) ? sorted : nil
    }
}
