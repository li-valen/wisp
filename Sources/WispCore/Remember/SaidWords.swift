/// A sentence as words in small letters that still know where they stood, so that a part of it can be kept just as it was said.
struct SaidWords {
    struct Word {
        /// In small letters, with a straight apostrophe.
        let small: String
        let range: Range<String.Index>
    }

    let text: String
    private let all: [Word]
    private(set) var words: ArraySlice<Word>

    init(_ text: String) {
        self.text = text
        all = text.split { !$0.isLetter && !$0.isNumber && !Self.apostrophes.contains($0) }.compactMap { part in
            let small = String(part.lowercased().map { Self.apostrophes.contains($0) ? "'" : $0 }.drop { $0 == "'" })
            return small.isEmpty ? nil : Word(small: Self.usual[small] ?? small, range: part.startIndex ..< part.endIndex)
        }
        words = all[...]
    }

    private static let apostrophes: Set<Character> = ["'", "\u{2019}"]
    /// Between the words, and no part of them. "C++" and "$5" keep their signs.
    private static let separators: Set<Character> = [",", ".", ";", ":", "!", "?", "\u{2026}", "-", "\u{2013}", "\u{2014}"]
    /// Without the apostrophe, as somebody types it.
    private static let usual = ["dont": "don't", "im": "i'm", "ive": "i've", "wont": "won't", "cant": "can't"]

    var small: [String] { words.map(\.small) }
    var line: String { small.joined(separator: " ") }
    var isEmpty: Bool { words.isEmpty }
    var count: Int { words.count }

    func starts(with phrase: [String]) -> Bool { words.count >= phrase.count && zip(words, phrase).allSatisfy { $0.small == $1 } }
    func ends(with phrase: [String]) -> Bool { words.count >= phrase.count && zip(words.suffix(phrase.count), phrase).allSatisfy { $0.small == $1 } }

    func dropFirst(_ count: Int) -> SaidWords { with(words.dropFirst(count)) }
    func dropLast(_ count: Int) -> SaidWords { with(words.dropLast(count)) }
    func prefix(_ count: Int) -> SaidWords { with(words.prefix(count)) }

    /// What comes after these words, or nil if it does not begin with them.
    func after(_ phrase: [String]) -> SaidWords? { starts(with: phrase) ? dropFirst(phrase.count) : nil }

    private func with(_ words: ArraySlice<Word>) -> SaidWords {
        var next = self
        next.words = words
        return next
    }

    /// These words as they were said, on one line and without the commas and full stops around them.
    var said: String {
        guard !words.isEmpty else { return "" }
        let start = words.startIndex > all.startIndex ? all[words.startIndex - 1].range.upperBound : text.startIndex
        let end = words.endIndex < all.endIndex ? all[words.endIndex].range.lowerBound : text.endIndex
        return Self.trimmed(text[start ..< end]).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func trimmed(_ part: Substring) -> Substring {
        let isAround = { (sign: Character) in sign.isWhitespace || separators.contains(sign) }
        let rest = part.drop(while: isAround)
        return rest.prefix(rest.reversed().drop(while: isAround).count)
    }
}
