import WispCanvas
import WispCore
import WispMath
import WispVisuals

/// What Claude is told about a question that asks for LaTeX.
enum LaTeXNote {
    /// Goes right in front of the question. Nil for every other question, and for a proof that still has to be written. The system
    /// prompt stays as it is.
    static func text(for question: String, isMarked: Bool = false) -> String? {
        LaTeXWords.wish(in: question).flatMap { $0.mayBeNew ? nil : isMarked ? markedRules : rules }
    }

    static let rules = rules(for: "the formula at the mouse pointer")
    /// Something was circled while asking, and the note about that says where it is.
    static let markedRules = rules(for: "what was marked")

    private static func rules(for formula: String) -> String { """
    This asks for the LaTeX of \(formula), or of the one it names. Start a new board: @board math "title" \
    with one @math per displayed line, even past 12, or @board diagram "title". The title names it. Copy exactly what is there: \
    correct nothing, add no reasons. If a sign can't be read, say which. Say few words, and never that it was copied.
    """ }
}

/// What came of a copy, in the words that Wisp says.
struct LaTeXCopy: Equatable {
    /// Whether there is something new on the clipboard now.
    let isDone: Bool
    /// Whether that is everything, just as it is on the board.
    var isWhole = false
    let words: String

    static let copied = "Copied."
    static let nothing = LaTeXCopy(isDone: false, words: "Nothing was copied.")
    static let notUnderstood = LaTeXCopy(isDone: false, words: "Nothing was copied. Just say: copy that as LaTeX.")
    /// After an answer that was wanted as LaTeX.
    static let nextStep = "For the LaTeX of it, say: copy that as LaTeX."
    static let notWritten = LaTeXCopy(isDone: false, words: "The clipboard did not take it. Try once more.")
    static let needsDrawing = "The LaTeX comes on a board. Turn on \(Switch.drawings.title) in the panel, then ask again."

    /// A board of shapes, or a plane. Math in nodes is in no order that LaTeX has a form for.
    static func noMath(on board: LiveVisual) -> LaTeXCopy {
        guard board.math.plane.matrix == nil else {
            return LaTeXCopy(isDone: false, words: "A moving plane has no LaTeX form. Ask for the matrix on a board of its own first.")
        }
        if board.page?.hasMath == true { return LaTeXCopy(isDone: false, words: "The formulas on this board sit among words, and that has no LaTeX form.") }
        let texts = board.ink.nodes.map(\.text) + board.ink.edges.map(\.label) + board.ink.columns.flatMap(\.items)
        let hasFormulas = texts.contains(where: MathText.hasMath)
        return LaTeXCopy(
            isDone: false,
            words: hasFormulas ? "The formulas on this board sit in boxes, and that has no LaTeX form." : "There is no math on this board."
        )
    }

    /// An answer that lost some of its lines on the way. Asking again helps, unless a board cannot hold them all.
    static func incomplete(_ open: OpenBoard) -> LaTeXCopy {
        let math = open.board.math
        let isFull = math.lines.count >= MathLimits.lines || math.objects.count >= MathLimits.objects || math.maps.count >= MathLimits.maps
        if isFull { return LaTeXCopy(isDone: false, words: "That is more than one board holds, so nothing was copied. Ask for one part at a time.") }
        return LaTeXCopy(isDone: false, words: "\(lost(from: open) ?? "Something") did not come through, so nothing was copied. Ask once more.")
    }

    /// What to say when nothing is wrong. It names the board when another one could have been meant.
    static func done(_ open: OpenBoard, isOneOfSeveral: Bool, wantsOneFormula: Bool) -> String {
        let title = isOneOfSeveral ? name(of: open) : nil
        guard wantsOneFormula, open.board.math.lines.count > 1 else { return title.map { "Copied \($0)." } ?? copied }
        return title.map { "Copied all of \($0)." } ?? "Copied the whole board."
    }

    /// Names everything that could not be read or shown. `done` is said when that is nothing. `lost` never got onto the board.
    static func result(of latex: MathBoardLaTeX, done: String, lost: String? = nil) -> LaTeXCopy {
        let isDone = latex.source != nil
        let wrong = wrong(latex.flaws).map { wrong in
            wrong.words + (isDone ? ", so I left \(wrong.isSeveral ? "them" : "it") out. The rest is copied." : ", so nothing was copied.")
        }
        guard isDone else { return LaTeXCopy(isDone: false, words: wrong ?? nothing.words) }
        let notes = (lost.map { ["\($0) of it never arrived."] } ?? []) + latex.losses.map(note)
        return LaTeXCopy(isDone: true, isWhole: wrong == nil && notes.isEmpty, words: ([wrong ?? done] + notes).joined(separator: " "))
    }

    /// Several boards at once. When something is wrong, it is said on which board.
    static func result(ofAll parts: [(board: OpenBoard, latex: MathBoardLaTeX)]) -> LaTeXCopy {
        let isDone = parts.allSatisfy { $0.latex.source != nil }
        let copies = parts.map { part in
            (name: name(of: part.board), copy: result(of: part.latex, done: copied, lost: lost(from: part.board)))
        }
        let troubled = copies.filter { isDone ? !$0.copy.isWhole : !$0.copy.isDone }
            .map { [$0.name, $0.copy.words].compactMap { $0 }.joined(separator: ": ") }
        guard isDone else { return LaTeXCopy(isDone: false, words: troubled.joined(separator: " ")) }
        let all = parts.count == 2 ? "Copied both boards." : "Copied all \(parts.count) boards."
        return LaTeXCopy(isDone: true, isWhole: troubled.isEmpty, words: ([all] + troubled).joined(separator: " "))
    }

    private static func name(of open: OpenBoard) -> String? {
        let title = MathText.spoken(open.board.title)
        return title.isEmpty ? nil : "“\(title)”"
    }

    /// What Claude sent for a board and that is not on it. Nil when that is nothing.
    static func lost(from open: OpenBoard) -> String? {
        let part = open.board.latexKind == .diagram ? "part" : "line"
        return open.missingLines == 0 ? nil : open.missingLines == 1 ? "One \(part)" : "\(open.missingLines) \(part)s"
    }

    private static func note(on loss: PaperLoss) -> String {
        switch loss {
        case .strokes: return "The cancel strokes are left out."
        case .numbers: return "The equation numbers are left out."
        case .colors: return "The colors are left out."
        case .letters: return "Some letters are set in another style."
        }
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
