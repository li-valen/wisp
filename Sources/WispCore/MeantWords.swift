import Foundation

/// The words of a sentence that say what it is about, in a form in which "five" and "5", or "charged" and "charges", are the same.
struct MeantWords: Equatable {
    let all: Set<String>

    init(_ text: String) { self.init(words: text.split(whereSeparator: \.isWhitespace).map(String.init)) }
    init(words: [String]) { all = Set(words.flatMap(Self.keys)) }

    func shared(with other: MeantWords) -> Set<String> { all.intersection(other.all) }

    static func isNumber(_ key: String) -> Bool { key.contains(where: \.isNumber) }

    private static let endings = ["ing", "ed", "es", "s", "al"]
    private static let shortest = 5
    private static let units = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve"]
    private static let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    /// Little words say nothing about what is meant, in the languages that Wisp mostly hears.
    private static let little = Set("""
    the a an of on in to and or is it its this that at for from with by are was were be been as here there they you your i he she we not no but so if can has have had \
    just than then more most only will would which who what when where how about into over also all any out up do does did their them his her our my me us these those \
    der die das ein eine einen einem einer und oder ist es im am von zu mit den dem des auf für nicht aber so wenn als auch nur noch sie er wir ihr man hier sind war wird \
    le la les un une des et ou est il elle dans de du au aux avec pour pas mais que qui ce cette sur par sont \
    el los las una y o es en del al con por no pero que se su esta este son
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// "twenty-three" is one number, and "check-in" is two words.
    private static func keys(_ word: String) -> [String] {
        let plain = word.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "€$£%")))
        let parts = plain.split(whereSeparator: { $0 == "-" || $0 == "–" || $0 == "/" }).map(String.init)
        if parts.count == 2, let ten = tens.firstIndex(of: parts[0]), let unit = units.prefix(9).firstIndex(of: parts[1]) { return ["\((ten + 2) * 10 + unit + 1)"] }
        return parts.compactMap(key)
    }

    private static func key(_ word: String) -> String? {
        if let unit = units.firstIndex(of: word) { return "\(unit + 1)" }
        if let ten = tens.firstIndex(of: word) { return "\((ten + 2) * 10)" }
        if isNumber(word) { return word.filter { $0.isNumber || $0 == "." || $0.isLetter } }
        let word = word.hasSuffix("'s") ? String(word.dropLast(2)) : word
        guard word.contains(where: \.isLetter), !little.contains(word) else { return nil }
        guard word.count >= shortest, let ending = endings.first(where: word.hasSuffix) else { return word }
        return String(word.dropLast(ending.count))
    }
}
