/// A part of a label: words, or LaTeX to typeset within them.
public enum LabelRun: Equatable, Sendable {
    case text(String), math(String)
}

/// Finds the formulas in titles, node text, labels and notes, which are written as `$...$`.
///
/// The rule is the one Pandoc uses, so money stays text: no blank just inside the dollar signs, and no digit right
/// after the second. `\$` is a dollar sign.
public enum InlineMath {
    /// The parts of `label` in order. None is empty, and a label without formulas is one text run.
    public static func runs(in label: String) -> [LabelRun] {
        var runs: [LabelRun] = []
        var start = label.startIndex
        for formula in ranges(in: label) {
            runs += text(label[start..<formula.lowerBound])
            runs.append(.math(String(label[formula].unicodeScalars.dropFirst().dropLast())))
            start = formula.upperBound
        }
        return runs + text(label[start...])
    }

    private static func text(_ part: Substring) -> [LabelRun] {
        part.isEmpty ? [] : [.text(String(part).replacing("\\$", with: "$"))]
    }

    /// Where the formulas are, dollar signs included.
    static func ranges(in label: String) -> [Range<String.Index>] {
        let scalars = label.unicodeScalars
        var ranges: [Range<String.Index>] = []
        var start = scalars.startIndex
        while let open = dollarSign(in: scalars[start...]) {
            start = scalars.index(after: open)
            guard let close = dollarSign(in: scalars[start...]), isFormula(scalars[start..<close]) else { continue }
            let end = scalars.index(after: close)
            if end < scalars.endIndex, ("0"..."9").contains(scalars[end]) { continue }
            ranges.append(open..<end)
            start = end
        }
        return ranges
    }

    private static func isFormula(_ body: Substring.UnicodeScalarView) -> Bool {
        guard let first = body.first, let last = body.last else { return false }
        return !first.properties.isWhitespace && !last.properties.isWhitespace && LatexNesting.isSafe(String(body))
    }

    /// The first dollar sign that is not escaped. `scalars` must not start inside an escape.
    private static func dollarSign(in scalars: Substring.UnicodeScalarView) -> String.Index? {
        var isEscaped = false
        return scalars.indices.first { index in
            defer { isEscaped = scalars[index] == "\\" && !isEscaped }
            return scalars[index] == "$" && !isEscaped
        }
    }
}
