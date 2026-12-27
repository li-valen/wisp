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

/// Bounds how deep LaTeX nests. Its parsers and renderers recurse, so a hostile formula could overflow their stack.
enum LatexNesting {
    private static let openers: Set<String> = ["left", "begin"]
    private static let closers: Set<String> = ["right", "end"]

    static func isSafe(_ latex: String) -> Bool {
        depth(of: latex) <= CanvasLimits.mathDepth
    }

    /// Counts groups, `\left` and `\begin`, and also commands in a row, since each of `\sqrt\sqrt\sqrt x` takes the
    /// next as its argument.
    private static func depth(of latex: String) -> Int {
        var rest = latex.unicodeScalars[...]
        var levels: [Int] = []
        var (open, inRow, deepest) = (0, 0, 0)
        while let scalar = rest.popFirst() {
            let command = scalar == "\\" ? takeCommand(&rest) : nil
            if scalar == "{" || command.map(openers.contains) == true {
                levels.append(inRow + 1)
                open += inRow + 1
                inRow = 0
            } else if scalar == "}" || command.map(closers.contains) == true {
                open -= levels.popLast() ?? 0
                inRow = 0
            } else if command != nil {
                inRow += 1
            } else if scalar != " " {
                inRow = 0
            }
            deepest = max(deepest, open + inRow)
        }
        return deepest
    }

    /// The name after a backslash: ASCII letters, or any one other character.
    private static func takeCommand(_ rest: inout Substring.UnicodeScalarView) -> String {
        let letters = rest.prefix { $0.properties.isAlphabetic && $0.isASCII }
        let name = letters.isEmpty ? rest.prefix(1) : letters
        rest = rest[name.endIndex...]
        return String(name)
    }
}
