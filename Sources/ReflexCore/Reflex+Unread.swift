import LiveWatchCore

extension Reflex {
    /// How far around a click the words of a button are looked for.
    private static let around = (across: 320, down: 80)
    private static let most = 60
    /// Whatever fills that much of the area, as a signal does, is no button.
    private static let ground = 10

    /// Right before a click: what was found by its color, its place or a change can be something else by now. "Next" is "Buy now", in the same place and the same
    /// color, and the watch beside the program hears of that half a second later. So words that nobody has read yet are read, once for each look. What has no
    /// words, as a target or a light, costs next to nothing.
    func readsWhatIsThere(_ box: PixelRect) throws {
        guard box.area * Self.ground < area.area else { return }
        let picture = newest, (x, y) = (box.midX, box.midY)
        guard let place = PixelRect(x: x - Self.around.across / 2, y: y - Self.around.down / 2, width: Self.around.across, height: Self.around.down).intersection(picture.frame) else { return }
        let isUnderIt = { (words: PixelRect) in words.padded(by: words.height).contains(x: x, y: y) }
        // A round target is as wide as it is high, and so is a single letter.
        let new = WordBoxes.find(in: picture, place).filter { word in
            word.width * 2 > word.height * 3 && isUnderIt(word) && !harmless.contains { $0.moved(to: word).map(picture.shows) ?? false }
        }
        guard !new.isEmpty else { return }
        for line in parts.reader.lines(picture, in: place) where isUnderIt(line.box) { try parts.hands.mayPress(line.text) }
        harmless = harmless.suffix(Self.most - new.count) + new.map(picture.patch)
    }
}
