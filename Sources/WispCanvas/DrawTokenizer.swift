enum DrawToken {
    /// `text` was in quotes. It is as written, except that `\"` is already a quote.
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
    ///
    /// Backslashes are LaTeX and stay. Only `\"` is an escape. `\\` is a line break in LaTeX, so a quote right after
    /// it closes the string: `"a \\"` holds `a \\`.
    private static func takeText(_ rest: inout Substring.UnicodeScalarView) throws -> String {
        var raw = String.UnicodeScalarView()
        var isEscaped = false
        rest.removeFirst()
        while let scalar = rest.popFirst() {
            if scalar == "\"" {
                if isEscaped {
                    raw.removeLast()
                } else {
                    guard rest.first.map(isBlank) ?? true else { throw MalformedLine() }
                    return String(raw)
                }
            }
            raw.append(scalar)
            isEscaped = scalar == "\\" && !isEscaped
        }
        throw MalformedLine()
    }
}
