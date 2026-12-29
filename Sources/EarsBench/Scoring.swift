import Foundation

/// Words in the form in which they are compared: without case, punctuation and filler, and with numbers and signs written out, because one
/// recognizer writes "10:30" and another one "ten thirty", and both have understood it.
enum PlainWords {
    private static let filler: Set<String> = ["um", "umm", "uh", "uhh", "uhm", "erm", "er", "hm", "hmm", "ah"]
    private static let signs = [
        "%": " percent ", "=": " equals ", "+": " plus ", "\u{00D7}": " times ", "\u{00B2}": " squared ", "^2": " squared ", "&": " and ", "\u{00B0}": " degrees ",
        "\u{221A}": " square root of ",
    ]
    /// Two ways to write the same.
    private static let same = [
        "ok": "okay", "gonna": "going to", "wanna": "want to", "x^2": "x squared", "p.m": "pm", "a.m": "am", "vs": "versus", "x2": "x squared",
        "whats": "what is", "what's": "what is", "i'm": "i am", "i'd": "i would", "that's": "that is", "i'll": "i will", "email": "e mail",
        "2nd": "second", "1st": "first", "3rd": "third",
    ]

    static func of(_ text: String) -> [String] {
        let written = signs.reduce(text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
        return written.split { $0.isWhitespace || "-\u{2013}\u{2014}/\u{2026}".contains($0) }
            .flatMap { words(in: String($0)) }.filter { !filler.contains($0) }
    }

    private static func words(in piece: String) -> [String] {
        let bare = piece.trimmingCharacters(in: .punctuationCharacters.union(.symbols).subtracting(CharacterSet(charactersIn: "$")))
        guard !bare.isEmpty else { return [] }
        if let other = same[bare] { return other.components(separatedBy: " ") }
        if bare.contains(where: \.isNumber) { return numbers(in: bare) }
        return [bare.replacingOccurrences(of: "'", with: "")]
    }

    private static func numbers(in piece: String) -> [String] {
        let money = piece.hasPrefix("$")
        let digits = piece.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "")
        let spelled = digits.split { $0 == ":" || $0 == "." }.flatMap { part -> [String] in
            guard let number = Int(part) else { return [String(part)] }
            return spelledOut(number)
        }
        return spelled + (money ? ["dollars"] : [])
    }

    private static func spelledOut(_ number: Int) -> [String] {
        let format = NumberFormatter()
        (format.numberStyle, format.locale) = (.spellOut, Locale(identifier: "en_US"))
        let text = format.string(from: NSNumber(value: number)) ?? String(number)
        return text.split { $0 == " " || $0 == "-" }.map(String.init)
    }
}

/// How well one recording was understood.
struct Score: Equatable, Sendable {
    let words: Int
    let errors: Int
    let names: Int
    let missedNames: [String]
    /// Expected words that were written although nobody said them.
    let invented: [String]

    var isRight: Bool { errors == 0 }

    init(_ heard: String, against written: String, expecting expected: [String] = []) {
        let got = PlainWords.of(heard)
        // "and" inside of a number is a matter of taste.
        let options = Reference.spellings(of: written).flatMap { option -> [[String]] in
            let words = PlainWords.of(option)
            return words.contains("hundred") ? [words, Self.withoutAnd(words)] : [words]
        }
        let best = options.map { (words: $0, errors: Self.distance($0, got)) }.min { $0.errors < $1.errors }
        (words, errors) = (best?.words.count ?? 0, best?.errors ?? got.count)
        let all = Reference.names(in: written)
        names = all.count
        missedNames = all.filter { !Self.contains(PlainWords.of($0), in: got) }
        let said = PlainWords.of(Reference.plain(written))
        invented = expected.filter { Self.contains(PlainWords.of($0), in: got) && !Self.contains(PlainWords.of($0), in: said) }
    }

    private static func withoutAnd(_ words: [String]) -> [String] {
        words.enumerated().filter { index, word in !(word == "and" && index > 0 && words[index - 1] == "hundred") }.map(\.element)
    }

    /// A name counts as heard if its letters are there, also as one word or as several: "over leaf" is Overleaf to a reader, but not to Wisp, so
    /// only spaces between its own parts are forgiven.
    private static func contains(_ name: [String], in heard: [String]) -> Bool {
        guard !name.isEmpty else { return true }
        let joined = name.joined()
        return heard.contains(joined) || heard.indices.contains { heard[$0...].starts(with: name) }
    }

    /// The least number of words to change, add or leave out.
    static func distance(_ one: [String], _ other: [String]) -> Int {
        var row = Array(0...other.count)
        for (i, word) in one.enumerated() {
            var next = [i + 1]
            for (j, heard) in other.enumerated() { next.append(min(next[j] + 1, row[j + 1] + 1, row[j] + (word == heard ? 0 : 1))) }
            row = next
        }
        return row[other.count]
    }
}
