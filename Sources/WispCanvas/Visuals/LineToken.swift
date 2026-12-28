/// A word, or a text in quotes, on a draw line. The lines of a stage are cut the way the math lines are, so that a backslash in
/// quotes means LaTeX everywhere.
public enum LineToken: Equatable, Sendable {
    /// `text` was in quotes, and is already cleaned and cut to the limits of a label.
    case word(String), text(String)

    /// Nil for a line with a quote that does not close, or one in the middle of a word.
    public static func tokens(in line: String) -> [LineToken]? {
        var tokens: [LineToken] = []
        var rest = line.unicodeScalars[...]
        while let start = rest.firstIndex(where: { !isBlank($0) }) {
            rest = rest[start...]
            if rest.first == "\"" {
                rest.removeFirst()
                guard let text = LiteralText.takeQuoted(&rest), rest.first.map(isBlank) ?? true else { return nil }
                tokens.append(.text(LiteralText.label(text)))
            } else {
                let end = rest.firstIndex(where: isBlank) ?? rest.endIndex
                guard !rest[..<end].contains("\"") else { return nil }
                tokens.append(.word(String(Substring(rest[..<end]))))
                rest = rest[end...]
            }
        }
        return tokens
    }

    private static func isBlank(_ scalar: Unicode.Scalar) -> Bool { scalar == " " || scalar == "\t" || scalar == "\r" }
}
