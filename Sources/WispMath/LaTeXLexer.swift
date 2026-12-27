/// Why a formula is shown as plain text instead. Only for tests and logs, never for the board.
struct LaTeXError: Error, Equatable {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

enum LaTeXToken: Equatable, Sendable {
    /// Without its backslash. One letter or more, or one other character.
    case command(String)
    case character(Character)
    case space, open, close, sup, sub, column, row
}

enum LaTeXLexer {
    /// Never fails. A backslash at the very end is dropped by the plain text and refused by the parser.
    static func tokens(in source: String) -> [LaTeXToken] {
        var tokens: [LaTeXToken] = []
        var rest = Substring(isDoubleEscaped(source) ? source.replacing("\\\\", with: "\\") : source)
        while let first = rest.popFirst() {
            switch first {
            case "\\": tokens.append(command(&rest))
            case "{": tokens.append(.open)
            case "}": tokens.append(.close)
            case "^": tokens.append(.sup)
            case "_": tokens.append(.sub)
            case "&": tokens.append(.column)
            case "~": tokens.append(.command(" "))
            case "$": continue
            case _ where first.isWhitespace: if tokens.last != .space { tokens.append(.space) }
            case _ where first.unicodeScalars.allSatisfy(isInvisible): continue
            default: tokens.append(.character(first))
            }
        }
        return tokens
    }

    private static func command(_ rest: inout Substring) -> LaTeXToken {
        let letters = rest.prefix { $0.isASCII && $0.isLetter }
        guard letters.isEmpty else {
            rest = rest.dropFirst(letters.count)
            guard rest.first == "*", MathVocabulary.starred.contains(String(letters)) else { return .command(String(letters)) }
            rest = rest.dropFirst()
            return .command(letters + "*")
        }
        guard let next = rest.popFirst() else { return .command("") }
        if next == "\\" { return .row }
        return .command(next.isWhitespace ? " " : String(next))
    }

    /// `\\frac` is a row break and "frac". When every command in a formula looks like that, someone escaped it twice.
    private static func isDoubleEscaped(_ source: String) -> Bool {
        source.contains(#/\\\\[A-Za-z]{2}/#) && !source.contains(#/(?:^|[^\\])\\[A-Za-z]/#)
    }

    private static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
        [.format, .control, .unassigned, .surrogate, .privateUse].contains(scalar.properties.generalCategory)
    }
}
