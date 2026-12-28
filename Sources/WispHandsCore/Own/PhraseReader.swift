/// Phrases and what each of them means. They are written as patterns: "go|switch? to? the? next tab" has either word at a bar, and may go
/// without the ones before a question mark.
struct Phrases<Value: Sendable>: Sendable {
    /// By their first word, because every word that is heard is looked up in all of them. The longest come first.
    private let entries: [String: [(words: [String], value: Value)]]

    init(_ patterns: [(String, Value)]) {
        let all = patterns.flatMap { pattern, value in Self.sentences(of: pattern).map { (words: $0, value: value) } }
        entries = Dictionary(grouping: all) { $0.words[0] }.mapValues { $0.sorted { $0.words.count > $1.words.count } }
    }

    private static func sentences(of pattern: String) -> [[String]] {
        pattern.split(separator: " ").reduce([[]]) { sentences, part in
            let choices = part.split { "|?".contains($0) }.map(String.init)
            let longer = sentences.flatMap { sentence in choices.map { sentence + [$0] } }
            return part.hasSuffix("?") ? sentences + longer : longer
        }
    }

    /// The longest one that comes next.
    func next(in words: ArraySlice<String>) -> (value: Value, length: Int)? {
        words.first.flatMap { entries[$0] }?.first { words.starts(with: $0.words) }.map { ($0.value, $0.words.count) }
    }

    var firstWords: Set<String> { Set(entries.keys) }

    /// Whether one of them begins with all of these words and goes on.
    func goOn(after words: ArraySlice<String>) -> Bool {
        guard let first = words.first else { return true }
        return entries[first]?.contains { $0.words.count > words.count && $0.words.starts(with: words) } ?? false
    }
}

extension Phrases where Value == Bool {
    /// Those that only have to be there.
    init(_ patterns: String...) { self.init(patterns.map { ($0, true) }) }
}

/// Reads a sentence from its first word on, and notices when it ended where more could have come.
struct PhraseReader {
    private(set) var rest: ArraySlice<String>
    private(set) var mayGoOn = false

    init(_ words: ArraySlice<String>) { rest = words }

    var isAtEnd: Bool { rest.isEmpty }

    mutating func take<Value>(_ phrases: Phrases<Value>) -> Value? {
        mayGoOn = mayGoOn || phrases.goOn(after: rest)
        guard let (value, length) = phrases.next(in: rest) else { return nil }
        rest = rest.dropFirst(length)
        return value
    }

    mutating func takeDigits() -> Int? {
        guard let number = rest.first.flatMap({ Int($0) }) else { return nil }
        rest = rest.dropFirst()
        return number
    }

    /// Undoes what was read since then. What could have followed stays known.
    mutating func goBack(to earlier: PhraseReader) { rest = earlier.rest }
}
