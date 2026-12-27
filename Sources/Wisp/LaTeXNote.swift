import WispCanvas
import WispCore
import WispMath

/// What Claude is told about a question that asks for LaTeX.
enum LaTeXNote {
    /// Goes right in front of the question. Nil for every other question. The system prompt stays as it is.
    static func text(for question: String) -> String? { LaTeXWords.wish(in: question) == nil ? nil : rules }

    static let rules = """
    This asks for the LaTeX of the formula at the mouse pointer, or of the one it names. Start a new board with \
    @board math "LaTeX" and one @math per displayed line, or @board diagram "LaTeX" for a diagram. Copy exactly what is there: \
    correct nothing, add no reasons. If a sign can't be read, say which. Say only a few words, and never that it was copied.
    """
}

/// What came of a copy, in the words that Wisp says.
struct LaTeXCopy: Equatable {
    /// Whether there is something on the clipboard now.
    let isDone: Bool
    let words: String

    static let copied = "Copied."
    static let nothing = LaTeXCopy(isDone: false, words: "Nothing was copied.")
    static let notWritten = LaTeXCopy(isDone: false, words: "The clipboard did not take it. Try once more.")
    static let needsDrawing = "The LaTeX comes on a board. Turn on \(Switch.drawings.title) in the panel, then ask again."

    /// A board of shapes. Math in its nodes is in no order that LaTeX has a form for.
    static func noMath(on board: LiveBoard) -> LaTeXCopy {
        let texts = board.ink.nodes.map(\.text) + board.ink.edges.map(\.label) + board.ink.columns.flatMap(\.items)
        let hasFormulas = texts.contains(where: MathText.hasMath)
        return LaTeXCopy(
            isDone: false,
            words: hasFormulas ? "The formulas on this board sit in boxes, and that has no LaTeX form." : "There is no math on this board."
        )
    }

    /// Names everything that could not be read. `done` is said when that is nothing.
    static func result(of latex: MathBoardLaTeX, done: String) -> LaTeXCopy {
        let isDone = latex.source != nil
        guard let wrong = wrong(latex.flaws) else { return LaTeXCopy(isDone: isDone, words: done) }
        let end = !isDone ? ", so nothing was copied." : wrong.isSeveral ? ", so I left them out. The rest is copied." : ", so I left it out. The rest is copied."
        return LaTeXCopy(isDone: isDone, words: wrong.words + end)
    }

    private static func wrong(_ flaws: [MathBoardLaTeX.Flaw]) -> (words: String, isSeveral: Bool)? {
        guard let first = flaws.first else { return nil }
        let lines = flaws.compactMap { if case let .line(number) = $0 { String(number) } else { nil } }
        if lines.count > 1 { return ("Lines \(lines.dropLast().joined(separator: ", ")) and \(lines[lines.count - 1]) look wrong", true) }
        switch first {
        case let .line(number): return ("Line \(number) looks wrong", false)
        case let .object(row, col): return ("The object in row \(row), column \(col) looks wrong", false)
        case let .map(row, col, toRow, toCol):
            return ("The label from row \(row), column \(col) to row \(toRow), column \(toCol) looks wrong", false)
        }
    }
}
