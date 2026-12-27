import Foundation

/// The words of a board in a form that is quick to search.
struct ShelfIndex: Equatable, Sendable {
    /// The words with a space on both sides of each.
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

    /// How well a board fits what was asked for, best first. Whole words count more than words that only start like it, and
    /// those more than letters somewhere inside, which are often a coincidence but also find "eigen value".
    enum Fit: CaseIterable { case sameTitle, titleWords, titleStarts, words, starts, parts }

    /// Nil when a word is missing.
    func fit(_ search: [String]) -> Fit? { Fit.allCases.first { fits(search, $0) } }

    private func fits(_ search: [String], _ fit: Fit) -> Bool {
        switch fit {
        case .sameTitle: titleWords == search
        case .titleWords: search.allSatisfy { Self.isWord($0, in: title) }
        case .titleStarts: search.allSatisfy { title.contains(" " + $0) }
        case .words: search.allSatisfy { Self.isWord($0, in: everything) }
        case .starts: search.allSatisfy { everything.contains(" " + $0) }
        case .parts: holds(search)
        }
    }

    /// Whether these words, of which the last may still get longer, can be a name for this board. No words can be any board.
    func mayBeNamed(_ words: [String], isTitleOnly: Bool) -> Bool {
        guard let last = words.last else { return true }
        let text = isTitleOnly ? title : everything
        let isSaid = { (word: String) in isTitleOnly ? Self.isWord(word, in: text) : Self.has(word, in: text) }
        return words.dropLast().allSatisfy(isSaid) && (isSaid(last) || text.contains(" " + last))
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

    private static func joined(_ words: [String]) -> String { " " + words.joined(separator: " ") + " " }

    /// Whether this is one of the words, or the singular or plural of one.
    private static func isWord(_ word: String, in text: String) -> Bool {
        let forms = [word, word + "s"] + (word.hasSuffix("s") && word.count > shortest ? [String(word.dropLast())] : [])
        return forms.contains { text.contains(" " + $0 + " ") }
    }

    private static func has(_ word: String, in text: String) -> Bool { text.contains(word.count < shortest ? " " + word : word) }
}

public enum ShelfSearch {
    /// The boards that fit a spoken request best: by their whole title, then by words in it, then by any words on them. More
    /// than one is returned when they fit equally well. `ShelfEntry.matches` finds all of them for the same text.
    public static func best(for request: String, in entries: [ShelfEntry]) -> [ShelfEntry] {
        best(for: request, in: entries, by: ShelfIndex.Fit.allCases)
    }

    /// The boards with these words in the title. For a request that may not be about a board at all, so nothing less will do:
    /// "the project timeline" is not a board about projections.
    public static func titled(_ request: String, in entries: [ShelfEntry]) -> [ShelfEntry] {
        best(for: request, in: entries, by: [.sameTitle, .titleWords])
    }

    /// The boards with these words on them, as whole words. "The tab" is not a board about tables.
    public static func worded(_ request: String, in entries: [ShelfEntry]) -> [ShelfEntry] {
        best(for: request, in: entries, by: [.sameTitle, .titleWords, .words])
    }

    private static func best(for request: String, in entries: [ShelfEntry], by fits: [ShelfIndex.Fit]) -> [ShelfEntry] {
        let search = ShelfIndex.withoutFillers(ShelfIndex.words(in: request))
        guard !search.isEmpty else { return [] }
        let found = Dictionary(grouping: entries) { $0.index.fit(search) }
        return fits.lazy.compactMap { found[$0] }.first ?? []
    }

    /// The board that was closed last, of those that are still there and not open again. When none was closed, such as after a
    /// start of Wisp, it is the newest one, and one that is open only when there is no other.
    /// - Parameters:
    ///   - entries: The newest first.
    ///   - closed: The one that was closed last at the end.
    public static func last(kind: String?, in entries: [ShelfEntry], open: [UUID], closed: [UUID]) -> ShelfEntry? {
        let all = entries.filter { kind == nil || $0.kind == kind }
        let away = all.filter { !open.contains($0.id) }
        return closed.reversed().lazy.compactMap { id in away.first { $0.id == id } }.first ?? away.first ?? all.first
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
