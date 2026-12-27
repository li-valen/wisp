/// Cuts a long first sentence where a speaker would take a breath. The voice makes a sentence as a whole, and the longer it
/// is, the later it can start.
public enum BreathGroups {
    /// About five seconds of speech, which is where the voice has to switch to a slower way of making it.
    private static let longest = 75
    /// A shorter piece would sound chopped off, or be over before the next one is ready.
    private static let shortest = 24
    /// Words that start a new thought, in the order of how well they do.
    private static let openers: [Set<String>] = [
        ["and", "but", "so", "because", "which", "while", "although", "unless", "until", "whereas"],
        ["then", "when", "where", "if", "that", "who", "or", "before", "after", "since", "as"],
        ["to", "with", "from", "into", "in", "on", "at", "for", "by", "under", "near", "of"],
    ]

    public static func split(_ sentence: String) -> [String] {
        guard sentence.count > longest, let cut = bestCut(in: sentence) else { return [sentence] }
        let first = sentence[..<cut].trimmed
        let endsWithMark = first.last.map { !$0.isLetter && !$0.isNumber } ?? true
        return [endsWithMark ? first : first + ",", sentence[cut...].trimmed]
    }

    /// The start of the second piece.
    private static func bestCut(in sentence: String) -> String.Index? {
        let gaps = sentence.indices.filter { sentence[$0] == " " }.filter { gap in
            let before = sentence.distance(from: sentence.startIndex, to: gap)
            return before >= shortest && before <= longest && sentence.count - before >= shortest
        }
        let marked = gaps.last { ",;:\u{2014}\u{2013}".contains(sentence[sentence.index(before: $0)]) }
        if let marked { return marked }
        for words in openers {
            if let gap = gaps.last(where: { words.contains(word(after: $0, in: sentence)) }) { return gap }
        }
        return nil
    }

    private static func word(after gap: String.Index, in sentence: String) -> String {
        sentence[sentence.index(after: gap)...].prefix { !$0.isWhitespace }.lowercased()
    }
}

private extension Substring {
    var trimmed: String {
        guard let first = firstIndex(where: { !$0.isWhitespace }), let last = lastIndex(where: { !$0.isWhitespace }) else { return "" }
        return String(self[first...last])
    }
}
