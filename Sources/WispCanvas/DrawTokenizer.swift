import Foundation

/// A word, or a text in quotes, on a draw line.
enum DrawToken {
    /// `text` was in quotes, and is already cleaned and cut.
    case word(String), text(String)
}

/// Works on scalars, not characters: a combining mark after a quote must not hide the quote.
enum DrawTokenizer {
    static func tokens(in line: String) throws -> [DrawToken] {
        var tokens: [DrawToken] = []
        var rest = line.unicodeScalars[...]
        while let start = rest.firstIndex(where: { !isBlank($0) }) {
            rest = rest[start...]
            tokens.append(rest.first == "\"" ? .text(try takeText(&rest)) : .word(try takeWord(&rest)))
        }
        return tokens
    }

    private static func isBlank(_ scalar: Unicode.Scalar) -> Bool {
        scalar == " " || scalar == "\t" || scalar == "\r"
    }

    private static func takeWord(_ rest: inout Substring.UnicodeScalarView) throws -> String {
        let end = rest.firstIndex(where: isBlank) ?? rest.endIndex
        let word = rest[..<end]
        guard !word.contains("\"") else { throw MalformedLine() }
        rest = rest[end...]
        return String(Substring(word))
    }

    /// Takes a quoted string, which must be closed and followed by a blank or the end of the line.
    private static func takeText(_ rest: inout Substring.UnicodeScalarView) throws -> String {
        var raw = String.UnicodeScalarView()
        rest.removeFirst()
        while let scalar = rest.popFirst() {
            if scalar == "\"" {
                guard rest.first.map(isBlank) ?? true else { throw MalformedLine() }
                return clean(raw)
            }
            raw.append(contentsOf: scalar == "\\" ? takeEscape(&rest) : [scalar])
        }
        throw MalformedLine()
    }

    /// `\"` and `\\` stand for the second character and `\n` for a space. Any other backslash is kept as written.
    private static func takeEscape(_ rest: inout Substring.UnicodeScalarView) -> [Unicode.Scalar] {
        guard let next = rest.first, next == "\"" || next == "\\" || next == "n" else { return ["\\"] }
        rest.removeFirst()
        return [next == "n" ? " " : next]
    }

    /// One space for each run of blanks and control characters, no marks that reorder text, and cut to the limit.
    private static func clean(_ raw: String.UnicodeScalarView) -> String {
        var text = String.UnicodeScalarView()
        for scalar in raw where !isReordering(scalar) {
            let isSpace = scalar.properties.isWhitespace || scalar.properties.generalCategory == .control
            guard isSpace else { text.append(scalar); continue }
            if let last = text.last, last != " " { text.append(" ") }
        }
        if text.last == " " { text.removeLast() }
        let label = String(text)
        return label.count > CanvasLimits.labelLength ? label.prefix(CanvasLimits.labelLength - 1) + "…" : label
    }

    private static func isReordering(_ scalar: Unicode.Scalar) -> Bool {
        (0x202A...0x202E).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value)
    }
}
