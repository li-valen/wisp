import WispCore

/// What could be a code from somebody's mails and chats: four digits or more, whatever stands between them, or a word with digits in the middle of it. Words can
/// say something as well, and nobody can tell which: this only knows codes.
enum CodeWords {
    /// - Parameter theirs: What they have said themselves is none.
    static func isIn(_ text: String, besides theirs: String) -> Bool {
        let known = RiskText(theirs).words, digits = Set(numbers(in: theirs))
        return numbers(in: text).contains { !digits.contains($0) } || RiskText(text).words.contains { !known.contains($0) && isMixed($0) }
    }

    /// Whether this word is one by itself.
    static func isOne(_ word: String) -> Bool { !numbers(in: word).isEmpty || isMixed(word) }

    /// "K7PQ" and "k7pq2", but not "iphone16" or "10am".
    private static func isMixed(_ word: String) -> Bool {
        let kinds = word.map(\.isNumber)
        return word.count >= 4 && zip(kinds, kinds.dropFirst()).filter { $0 != $1 }.count >= 2
    }

    private static func numbers(in text: String) -> [String] {
        let joined = between.replacing(in: dates.replacing(in: text, with: " "), with: "$1")
        return joined.split { !$0.isNumber }.map(String.init).filter { $0.count >= 4 && !year.matches($0) }
    }

    /// One or two signs before the next digit: "48-15-16", "4, 8, 1".
    private static let between = WordPattern("(\\d)[^\\p{L}\\d]{1,2}(?=\\d)")
    private static let year = WordPattern("^(?:19|20)\\d\\d$")
    /// Dates and times that stand by themselves: "12/29", "2026-12-30", "10:30".
    private static let dates = WordPattern("""
    (?<!\\d)(?<!\\d[/.:,_ -])(?:(?:19|20)\\d\\d[-/.](?:0?[1-9]|1[0-2])[-/.](?:0?[1-9]|[12]\\d|3[01])|\
    (?:0?[1-9]|[12]\\d|3[01])[-/.](?:0?[1-9]|[12]\\d|3[01])(?:[-/.](?:19|20)\\d\\d)?|(?:[01]?\\d|2[0-3]):[0-5]\\d)(?![/.:,_-]?\\d)
    """)
}
