/// Cuts a long sentence where a speaker would take a breath.
///
/// The voice makes each piece as a whole. A long piece starts later, needs far more memory, and leaves the fast path of
/// the model, which ends at six seconds of sound.
public enum BreathGroups {
    /// Letters that take about five and a half seconds to say at normal speed.
    public static let longest = 80

    /// How bad a place for a breath is. Fewer cuts are better than more, so even the best place costs something.
    private enum Cost {
        static let mark = 10
        static let newThought = 40
        static let addition = 60
        static let anywhere = 120
        /// For every letter that a piece is shorter than `comfortable`, because it would sound chopped off.
        static let short = 2
        static let tooLong = 1000
    }
    private static let comfortable = 30
    /// "7" is a whole word when it is said, and so is every letter of "PDF". Measured with what the model is given.
    private static let digitLength = 6
    private static let nameLength = 2
    private static let longestInitials = 5

    private static let newThought: Set<String> = [
        "and", "but", "so", "because", "which", "while", "although", "unless", "until", "whereas", "then", "when", "where", "if",
        "that", "who", "or", "before", "after", "since", "as",
    ]
    private static let addition: Set<String> = [
        "to", "with", "from", "into", "in", "on", "at", "for", "by", "under", "near", "of", "over", "through",
    ]

    /// Every piece ends in a mark, so the voice does not sound finished in the middle.
    public static func split(_ sentence: String, longest: Int = longest) -> [String] {
        let words = sentence.split(whereSeparator: \.isWhitespace).map(String.init)
        let ends = words.reduce(into: [0]) { $0.append($0[$0.count - 1] + spokenLength(of: $1) + 1) }
        guard ends[words.count] - 1 > longest else { return [sentence] }

        // The cheapest way to say everything up to each word, and where its last piece starts.
        var best = [(cost: 0, start: 0)]
        for end in 1...words.count {
            let near = (0..<end).reversed().prefix { $0 == end - 1 || ends[end] - ends[$0] - 1 <= longest }
            let ways = near.map { start in
                (cost: best[start].cost + cutCost(before: start, in: words)
                    + lengthCost(ends[end] - ends[start] - 1, longest: longest), start: start)
            }
            best.append(ways.min { $0.cost < $1.cost } ?? (Cost.tooLong, 0))
        }
        return pieces(of: words, startingAt: starts(in: best))
    }

    private static func starts(in best: [(cost: Int, start: Int)]) -> [Int] {
        var starts: [Int] = []
        var end = best.count - 1
        while end > 0 {
            end = best[end].start
            starts = [end] + starts
        }
        return starts
    }

    private static func pieces(of words: [String], startingAt starts: [Int]) -> [String] {
        zip(starts, starts.dropFirst() + [words.count]).map { start, end in
            let piece = words[start..<end].joined(separator: " ")
            let isOpen = end < words.count && (piece.last?.isLetter == true || piece.last?.isNumber == true)
            return isOpen ? piece + "," : piece
        }
    }

    private static func cutCost(before index: Int, in words: [String]) -> Int {
        guard index > 0 else { return 0 }
        if let last = words[index - 1].last, ",;:\u{2014}\u{2013}".contains(last) { return Cost.mark }
        let word = words[index].lowercased()
        if newThought.contains(word) { return Cost.newThought }
        return addition.contains(word) ? Cost.addition : Cost.anywhere
    }

    private static func lengthCost(_ length: Int, longest: Int) -> Int {
        length > longest ? Cost.tooLong + length : max(0, comfortable - length) * Cost.short
    }

    /// "x²" takes as long as "x squared".
    private static func spokenLength(of word: String) -> Int {
        let letters = word.filter(\.isLetter)
        let isSpelled = letters.count == 1 || (letters.count <= longestInitials && letters.allSatisfy(\.isUppercase))
        let isPlain = word.allSatisfy { $0.isLetter || ",.;:!?'\"".contains($0) }
        let reading = isPlain ? word : SpokenText.reading(of: word)
        return reading.reduce(isSpelled ? letters.count * (nameLength - 1) : 0) { $0 + ($1.isNumber ? digitLength : 1) }
    }
}
