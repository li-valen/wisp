/// A sentence as words in small letters that still know where they stood, so that a part of it can be kept just as it was said.
struct SaidWords {
    /// What was heard or written in front of a word.
    enum Pause { case none, comma, afterLetter, stop, question }

    struct Word {
        /// In small letters, with a straight apostrophe.
        let small: String
        let range: Range<String.Index>
        let pause: Pause
        /// Written with a capital letter, as names are.
        let isCapital: Bool
    }

    let text: String
    private let all: [Word]
    private(set) var words: ArraySlice<Word>

    init(_ text: String) {
        self.text = text
        all = text.split { !$0.isLetter && !$0.isNumber && !Self.apostrophes.contains($0) }.reduce(into: []) { all, part in
            let small = String(part.lowercased().map { Self.apostrophes.contains($0) ? "'" : $0 }.drop { $0 == "'" })
            guard !small.isEmpty else { return }
            let pause = all.last.map { Self.pause(in: text[$0.range.upperBound ..< part.startIndex], after: $0.small) } ?? .none
            let isCapital = part.first { $0.isLetter || $0.isNumber }?.isUppercase ?? false
            all += [Word(small: Self.usual[small] ?? small, range: part.startIndex ..< part.endIndex, pause: pause, isCapital: isCapital)]
        }
        words = all[...]
    }

    private static let apostrophes: Set<Character> = ["'", "\u{2019}"]
    /// Between the words, and no part of them. "C++" and "$5" keep their signs.
    private static let separators: Set<Character> = [",", ".", ";", ":", "!", "?", "\u{2026}", "-", "\u{2013}", "\u{2014}"]
    /// Without the apostrophe, as somebody types it.
    private static let usual = ["dont": "don't", "im": "i'm", "ive": "i've", "wont": "won't", "cant": "can't"]
    private static let titles: Set<String> = ["dr", "mr", "mrs", "ms", "prof", "st", "vs"]

    /// "3.5" and "Dr. Wu" have no pause. After a single letter, as in "e.g." and "I code in C.", nobody can say what the full stop means.
    private static func pause(in gap: Substring, after word: String) -> Pause {
        if gap.contains("?") { return .question }
        if gap.contains(where: { ".!;\u{2026}\n".contains($0) }), gap.contains(where: \.isWhitespace) {
            return titles.contains(word) ? .none : word.count == 1 && word.first?.isLetter ?? false ? .afterLetter : .stop
        }
        return gap.contains { ",:\u{2013}\u{2014}".contains($0) } || gap.contains(" - ") ? .comma : .none
    }

    var small: [String] { words.map(\.small) }
    var line: String { small.joined(separator: " ") }
    var isEmpty: Bool { words.isEmpty }
    var count: Int { words.count }
    /// The question mark at the very end. The recognizer puts it behind whatever was said with a rising voice.
    var isAsked: Bool { text.reversed().first { !$0.isWhitespace } == "?" }

    func starts(with phrase: [String]) -> Bool {
        guard let first = phrase.first else { return true }
        // Asked for a hundred phrases with every word that is heard, and nearly all of them end here.
        return words.first?.small == first && words.count >= phrase.count && zip(words, phrase).allSatisfy { $0.small == $1 }
    }

    func ends(with phrase: [String]) -> Bool { words.count >= phrase.count && zip(words.suffix(phrase.count), phrase).allSatisfy { $0.small == $1 } }

    func dropFirst(_ count: Int) -> SaidWords { with(words.dropFirst(count)) }
    func dropLast(_ count: Int) -> SaidWords { with(words.dropLast(count)) }
    func prefix(_ count: Int) -> SaidWords { with(words.prefix(count)) }

    /// What comes after these words, or nil if it does not begin with them.
    func after(_ phrase: [String]) -> SaidWords? { starts(with: phrase) ? dropFirst(phrase.count) : nil }
    func before(_ phrase: [String]) -> SaidWords? { ends(with: phrase) ? dropLast(phrase.count) : nil }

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

extension [[String]] {
    /// "Do it, go ahead" as words.
    static func phrases(_ text: String) -> [[String]] { text.split(separator: ",").map { $0.split(separator: " ").map(String.init) } }
}

extension [String] {
    /// Whether these words stand somewhere in it, one after the other.
    func has(_ phrase: [String]) -> Bool {
        count >= phrase.count && (0 ... count - phrase.count).contains { self[$0 ..< $0 + phrase.count].elementsEqual(phrase) }
    }

    func hasAny(of phrases: [[String]]) -> Bool { phrases.contains(where: has) }
    func hasNone(of words: Set<String>) -> Bool { words.isDisjoint(with: self) }
}
