import WispMath

/// Reads the quoted strings of a draw line. Backslashes in them are LaTeX and stay as they are. Only `\"` is an escape.
enum LiteralText {
    /// Pairs that some writers put around a whole formula. The longer of two that start alike comes first.
    private static let delimiters = [("$$", "$$"), ("$", "$"), ("\\(", "\\)"), ("\\[", "\\]")]

    /// Text for a title or a note, cut to its limit. It may hold formulas, see `InlineMath`.
    static func label(_ raw: String) -> String {
        let cleaned = clean(raw)
        let label = cleaned.last == " " ? String(cleaned.dropLast()) : cleaned
        return cut(label, to: InlineMath.ranges(in: label).isEmpty ? CanvasLimits.labelLength : MathLimits.symbolLength)
    }

    /// Half a formula could say something else, so a cut inside of one moves to its start.
    private static func cut(_ label: String, to limit: Int) -> String {
        guard label.count > limit else { return label }
        let end = label.index(label.startIndex, offsetBy: limit - 1)
        let split = InlineMath.ranges(in: label).first { $0.lowerBound < end && end < $0.upperBound }
        return label[..<(split?.lowerBound ?? end)] + "…"
    }

    /// A formula without the delimiters around it. Too long or too deep is malformed, never cut: a part could be wrong
    /// math. Whether it parses is for the renderer to find out.
    static func latex(_ raw: String, limit: Int) throws -> String {
        let latex = trimmed(withoutDelimiters(trimmed(clean(raw))))
        guard latex.count <= limit, LatexNesting.isSafe(latex) else { throw MathLine.Malformed() }
        return latex
    }

    /// Takes the rest of a quoted string with its closing quote, or nil when that never comes.
    ///
    /// `\\` is a line break in LaTeX, so a quote right after it closes the string: `"a \\"` holds `a \\`.
    static func takeQuoted(_ rest: inout Substring.UnicodeScalarView) -> String? {
        var raw = String.UnicodeScalarView()
        var isEscaped = false
        while let scalar = rest.popFirst() {
            if scalar == "\"" {
                guard isEscaped else { return String(raw) }
                raw.removeLast()
            }
            raw.append(scalar)
            isEscaped = scalar == "\\" && !isEscaped
        }
        return nil
    }

    /// A line for the engine's parser, written so that it reads the text that is meant here. It takes `\n` for a space and
    /// `\\` for one backslash, and it may cut a long label anywhere, even inside a formula.
    static func engineLine(_ line: String) -> String {
        guard line.unicodeScalars.contains(where: { $0 == "\\" || $0 == "$" }) else { return line }
        var (written, rest) = ("", line.unicodeScalars[...])
        while let quote = rest.firstIndex(of: "\"") {
            written += String(Substring(rest[...quote]))
            rest = rest[rest.index(after: quote)...]
            // An open quote is malformed, and stays so for the engine to drop.
            guard let text = takeQuoted(&rest) else { return written }
            let label = InlineMath.ranges(in: text).isEmpty ? text : cut(clean(text), to: CanvasLimits.labelLength)
            written += label.unicodeScalars.map { $0 == "\\" || $0 == "\"" ? "\\\($0)" : String($0) }.joined() + "\""
        }
        return written + String(Substring(rest))
    }

    private static func withoutDelimiters(_ latex: String) -> String {
        for (open, close) in delimiters
        where latex.count >= open.count + close.count && latex.hasPrefix(open) && latex.hasSuffix(close) {
            let inner = latex.dropFirst(open.count).dropLast(close.count)
            // "$a$ and $b$" is not one formula, and the end of "$x\$" is not a delimiter.
            let isWhole = !inner.contains(open) && !inner.contains(close) && !endsInsideCommand(inner)
            return isWhole ? String(inner) : latex
        }
        return latex
    }

    /// Without blanks at the ends. A last `\ ` loses its blank, so the backslash goes too.
    private static func trimmed(_ latex: String) -> String {
        var rest = latex.drop { $0 == " " }
        while rest.last == " " {
            rest = rest.dropLast()
            if endsInsideCommand(rest) { rest = rest.dropLast() }
        }
        return String(rest)
    }

    /// True after an odd number of backslashes, where the next character belongs to a command.
    private static func endsInsideCommand(_ latex: Substring) -> Bool {
        !latex.reversed().prefix { $0 == "\\" }.count.isMultiple(of: 2)
    }

    /// One space for each run of blanks and control characters, none at the start, and no marks that reorder text.
    private static func clean(_ raw: String) -> String {
        var text = String.UnicodeScalarView()
        for scalar in raw.unicodeScalars where !isReordering(scalar) {
            let isSpace = scalar.properties.isWhitespace || scalar.properties.generalCategory == .control
            guard isSpace else { text.append(scalar); continue }
            if let last = text.last, last != " " { text.append(" ") }
        }
        return String(text)
    }

    private static func isReordering(_ scalar: Unicode.Scalar) -> Bool {
        (0x202A...0x202E).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value)
    }
}
