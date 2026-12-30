/// Whether words are what Wisp itself was just saying.
public enum OwnWords {
    /// - Parameter own: What it was saying, from a bit before to a bit after the moment that it fell silent.
    public static func isPart(_ words: String, of own: String) -> Bool {
        let (heard, said) = (words.spokenWords, own.spokenWords)
        guard !heard.isEmpty, heard.count <= said.count else { return false }
        return (0...said.count - heard.count).contains { said[$0 ..< $0 + heard.count].elementsEqual(heard) }
    }

    /// What somebody has said without the words of Wisp's that were still in the air in front of it, as with a wireless loudspeaker, which is a third of a second
    /// late. Fewer than three of them can be anybody's.
    public static func without(_ words: String, ofIts own: String) -> String {
        let all = words.split(whereSeparator: \.isWhitespace).map(String.init)
        let count = (least ..< max(least, all.count)).last { isPart(all.prefix($0).joined(separator: " "), of: own) } ?? 0
        return all.dropFirst(count).joined(separator: " ")
    }

    private static let least = 3
}
