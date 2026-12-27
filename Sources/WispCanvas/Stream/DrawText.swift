import WispMath

/// Makes the quoted strings of a draw line fit to show.
enum DrawText {
    /// Pairs that some writers put around a whole formula. The longer of two that start alike comes first.
    private static let delimiters = [("$$", "$$"), ("$", "$"), ("\\(", "\\)"), ("\\[", "\\]")]

    /// Text for a title, node, label or note, cut to its limit. It may hold formulas, see `InlineMath`.
    static func label(_ raw: String) -> String {
        let cleaned = clean(raw)
        let label = cleaned.last == " " ? String(cleaned.dropLast()) : cleaned
        guard label.count > CanvasLimits.labelLength else { return label }
        let formulas = InlineMath.ranges(in: label)
        let limit = formulas.isEmpty ? CanvasLimits.labelLength : CanvasLimits.symbolLength
        guard label.count > limit else { return label }
        let end = label.index(label.startIndex, offsetBy: limit - 1)
        // Half a formula could say something else, so the cut moves to its start.
        let split = formulas.first { $0.lowerBound < end && end < $0.upperBound }
        return label[..<(split?.lowerBound ?? end)] + "…"
    }

    /// A formula without the delimiters around it. Too long or too deep is malformed, never cut: a part could be wrong
    /// math. Whether it parses is for the renderer to find out.
    static func latex(_ raw: String, limit: Int) throws -> String {
        let latex = trimmed(withoutDelimiters(trimmed(clean(raw))))
        guard latex.count <= limit, LatexNesting.isSafe(latex) else { throw MalformedLine() }
        return latex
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
