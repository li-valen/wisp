import Foundation

/// The words of a board in a form that is quick to search.
struct ShelfIndex: Equatable, Sendable {
    /// Each word with a space before it.
    private let title: String
    private let everything: String
    private let titleWords: [String]

    /// Shorter words only count at the start of a word, or "v" would find nearly every board.
    private static let shortest = 3
    private static let fillers: Set<String> = ["a", "an", "the", "and", "or", "of", "on", "in", "to", "for", "about", "with", "my"]

    init(title: String, lines: [String]) {
        let words = Self.words(in: title)
        titleWords = Self.withoutFillers(words)
        self.title = Self.joined(words)
        everything = Self.joined(words + Self.words(in: lines.map(DrawnWords.text).joined(separator: " ")))
    }

    func holds(_ search: [String]) -> Bool { search.allSatisfy { Self.has($0, in: everything) } }

    /// How well a board fits what was asked for, best first. Nil when a word is missing.
    enum Fit: Int, CaseIterable { case sameTitle, title, words }

    func fit(_ search: [String]) -> Fit? {
        if titleWords == search { return .sameTitle }
        if search.allSatisfy({ Self.has($0, in: title) }) { return .title }
        return holds(search) ? .words : nil
    }

    /// Small letters without accents. Signs and spaces only separate words.
    static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// What is left names the subject. A title such as "To be or not" may be nothing but fillers, and then they count.
    static func withoutFillers(_ words: [String]) -> [String] {
        let rest = words.filter { !fillers.contains($0) }
        return rest.isEmpty ? words : rest
    }

    private static func joined(_ words: [String]) -> String { words.map { " " + $0 }.joined() }

    private static func has(_ word: String, in text: String) -> Bool { text.contains(word.count < shortest ? " " + word : word) }
}

public enum ShelfSearch {
    /// The boards that fit a spoken request best: by their whole title, then by words in it, then by any words on them. More
    /// than one is returned when they fit equally well.
    public static func best(for request: String, in entries: [ShelfEntry]) -> [ShelfEntry] {
        let search = ShelfIndex.withoutFillers(ShelfIndex.words(in: request))
        guard !search.isEmpty else { return [] }
        let found = Dictionary(grouping: entries) { $0.index.fit(search) }
        return ShelfIndex.Fit.allCases.lazy.compactMap { found[$0] }.first ?? []
    }
}

/// What can be read in a draw line: everything between quotes. The names of commands and nodes cannot be seen on a board.
private enum DrawnWords {
    /// LaTeX that says how something is set, not what it is.
    private static let layout: Set<String> = [
        "left", "right", "big", "Big", "bigg", "Bigg", "bigl", "bigr", "Bigl", "Bigr", "middle", "frac", "dfrac", "tfrac", "sqrt", "text", "textbf", "textit",
        "operatorname", "mathbb", "mathbf", "mathcal", "mathfrak", "mathit", "mathrm", "mathsf", "boldsymbol", "quad", "qquad", "dots",
        "cdots", "ldots", "vdots", "ddots", "cdot", "hline", "displaystyle", "textstyle", "limits", "nolimits", "overline", "underline",
        "underbrace", "overbrace", "xrightarrow", "xleftarrow", "substack", "stackrel", "overset", "underset", "phantom",
    ]
    private static let quote = UInt8(ascii: "\""), backslash = UInt8(ascii: "\\"), space = UInt8(ascii: " ")
    private static let open = UInt8(ascii: "{"), close = UInt8(ascii: "}")

    static func text(of line: String) -> String {
        let bytes = Array(line.utf8)
        var (words, index, isQuoted) = ([UInt8](), 0, false)
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if byte == quote {
                isQuoted.toggle()
                words.append(space)
            } else if isQuoted {
                if byte == backslash { words += command(in: bytes, &index) } else { words.append(byte) }
            }
        }
        return String(decoding: words, as: UTF8.self)
    }

    /// The name of a LaTeX command that is a word, such as "ker" or "lambda". Moves on to what comes after it.
    private static func command(in bytes: [UInt8], _ index: inout Int) -> [UInt8] {
        let start = index
        while index < bytes.count, isLetter(bytes[index]) { index += 1 }
        let name = String(decoding: bytes[start ..< index], as: UTF8.self)
        if name.isEmpty { index = min(index + 1, bytes.count) }  // \" and \\ and \,
        if name == "begin" || name == "end" {
            let environment = skipBraces(in: bytes, &index)
            if name == "begin", environment.hasPrefix("array") { _ = skipBraces(in: bytes, &index) }  // its columns, such as {c|c}
        }
        let isWord = !name.isEmpty && name != "begin" && name != "end" && !layout.contains(name)
        return isWord ? [space] + Array(name.utf8) + [space] : [space]
    }

    private static func skipBraces(in bytes: [UInt8], _ index: inout Int) -> String {
        guard index < bytes.count, bytes[index] == open, let end = bytes[index...].firstIndex(of: close) else { return "" }
        defer { index = end + 1 }
        return String(decoding: bytes[(index + 1) ..< end], as: UTF8.self)
    }

    private static func isLetter(_ byte: UInt8) -> Bool { (65 ... 90).contains(byte) || (97 ... 122).contains(byte) }
}
