/// Whether words are what Wisp itself was just saying.
public enum OwnWords {
    /// - Parameter own: What it was saying, from a bit before to a bit after the moment that it fell silent.
    public static func isPart(_ words: String, of own: String) -> Bool {
        let (heard, said) = (words.spokenWords, own.spokenWords)
        guard !heard.isEmpty, heard.count <= said.count else { return false }
        return (0...said.count - heard.count).contains { said[$0 ..< $0 + heard.count].elementsEqual(heard) }
    }
}
