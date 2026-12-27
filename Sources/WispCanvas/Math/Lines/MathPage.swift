import CoreGraphics
import WispMath

/// How lines are set into the area of a board.
struct MathPage {
    typealias Formula = LaidOutMathBoard.Formula

    private enum Metrics {
        /// Below this width, reasons go under their lines.
        static let narrow: CGFloat = 430
        static let notesShare: CGFloat = 0.34
        /// Where the reasons start at least while a board grows, so that they rarely have to move for a longer line.
        static let notesStart: CGFloat = 0.3
        /// Between the longest line and the margin, and between the margin and the reasons.
        static let besideMargin: CGFloat = 26
        /// Above and below a line, in em. The ring around the line that the voice is on fits in.
        static let rowPadding: CGFloat = 0.34
        /// Short lines keep an even rhythm, as if each had a capital.
        static let lowestRow: CGFloat = 0.9
        static let betweenParts: CGFloat = 0.4
        /// The size of a line that is shown as words, where 1 is that of a step in a flow. Goes with the size of the formulas.
        static let plainScale: CGFloat = 1 / 20
        /// A very long left side must not push everything else off the board.
        static let widestLead: CGFloat = 0.55
    }

    /// One line, with y counted from the top of its content.
    struct RowBox {
        var formulas: [Formula] = []
        var words: LaidOutMathBoard.Words?
        var note: LaidOutMathBoard.Words?
        var relation: CGFloat?
        /// Of the formulas or words alone.
        var contentHeight: CGFloat = 0
        var height: CGFloat = 0

        var right: CGFloat { (formulas.map(\.frame.maxX) + (words.map { [$0.frame.maxX] } ?? [])).max() ?? 0 }
    }

    struct Arrangement {
        let attempt: MathAttempt
        let rows: [RowBox]
        /// The left side of the reasons, or nil when they are under their lines.
        let notesLeft: CGFloat?
        var height: CGFloat { rows.reduce(0) { $0 + $1.height } }
    }

    /// The room under the title.
    let area: CGRect
    let isSettled: Bool

    private var isNarrow: Bool { area.width < Metrics.narrow }

    // MARK: Fitting

    /// The board set this way, or nil when it does not fit.
    func arranged(_ lines: [MathBoardLine], _ attempt: MathAttempt) -> Arrangement? {
        let arrangement = arrangement(lines, attempt)
        return arrangement.map { $0.height <= area.height + 0.01 } == true ? arrangement : nil
    }

    /// When nothing fits, the smallest type is scaled down until it does.
    func squeezed(_ lines: [MathBoardLine], from smallest: CGFloat) -> Arrangement {
        let sizes = (0 ..< 40).lazy.map { smallest * pow(0.8, CGFloat($0)) }
        return sizes.compactMap { arranged(lines, MathAttempt(em: $0, breaksLines: true, shrinksLines: true)) }.first
            ?? Arrangement(attempt: MathAttempt(em: smallest), rows: [], notesLeft: nil)
    }

    private func arrangement(_ lines: [MathBoardLine], _ attempt: MathAttempt) -> Arrangement? {
        let notes = lines.map { note(of: $0, attempt) }
        let hasColumn = !isNarrow && notes.contains { $0 != nil }
        let notesWidth = hasColumn ? (notes.compactMap { $0?.frame.width }.max() ?? 0) + Metrics.besideMargin * 2 : 0
        let width = area.width - notesWidth
        guard width > 0 else { return nil }
        let lead = (lines.map(\.leadWidth).max() ?? 0) * attempt.em
        let anchor = attempt.shrinksLines ? min(lead, width * Metrics.widestLead) : lead
        var rows: [RowBox] = []
        for (line, note) in zip(lines, notes) {
            guard let content = content(line, attempt, width: width, anchor: anchor) else { return nil }
            rows.append(row(content, note, attempt))
        }
        let right = rows.map(\.right).max() ?? 0
        let least = isSettled ? 0 : min(area.width * Metrics.notesStart, width)
        return Arrangement(attempt: attempt, rows: rows, notesLeft: hasColumn ? max(right, least) + Metrics.besideMargin * 2 : nil)
    }

    private func note(of line: MathBoardLine, _ attempt: MathAttempt) -> LaidOutMathBoard.Words? {
        guard !line.line.note.isEmpty else { return nil }
        let width = isNarrow ? area.width : area.width * Metrics.notesShare
        // Balanced, as a label that is centered would be, but set flush left.
        let measured = LabelText(line.line.note, type: .node(.note), width: width / attempt.noteScale, isCentered: true)
        let text = LabelText(line.line.note, type: .node(.note), width: measured.size.width + 1, isCentered: false)
        return .init(text: text, corner: .zero, scale: min(attempt.noteScale, width / max(text.size.width, 1)))
    }

    private func row(_ content: RowBox, _ note: LaidOutMathBoard.Words?, _ attempt: MathAttempt) -> RowBox {
        let padding = Metrics.rowPadding * attempt.em
        let content = RowBox(
            formulas: content.formulas, words: content.words, note: note, relation: content.relation, contentHeight: content.contentHeight
        )
        let (math, words) = (max(content.contentHeight, attempt.em * Metrics.lowestRow), note?.frame.height ?? 0)
        let height = padding * 2 + (isNarrow ? math + (words > 0 ? words + padding / 2 : 0) : max(math, words))
        return RowBox(
            formulas: content.formulas, words: content.words, note: note, relation: content.relation, contentHeight: content.contentHeight,
            height: height
        )
    }

    // MARK: One line

    private func content(_ line: MathBoardLine, _ attempt: MathAttempt, width: CGFloat, anchor: CGFloat) -> RowBox? {
        let formula = line.formula
        if formula.isPlain { return plain(line, attempt, width: width) }
        let edge = MathRenderer.displayWeight
        guard !formula.tail.isEmpty else {
            let natural = (formula.lead.width + edge) * attempt.em
            guard natural <= width || attempt.shrinksLines else { return nil }
            return stacked([(formula.lead, 0, 0)], em: attempt.em * min(1, width / natural), left: 0, relation: nil)
        }
        let gap = MathRenderer.relationGap
        let widest = (formula.tail.map(\.width).max() ?? 0) + edge
        let whole = formula.tail.reduce(-gap) { $0 + $1.width + gap } + edge
        let needed = attempt.breaksLines ? widest : whole
        let fit = min(1, (width - anchor) / (needed * attempt.em), line.leadWidth > 0 ? anchor / (line.leadWidth * attempt.em) : 1)
        guard fit >= 0.999 || attempt.shrinksLines else { return nil }
        let em = attempt.em * min(1, fit)
        return stacked(broken(formula, room: (width - anchor) / em), em: em, left: anchor, relation: anchor)
    }

    /// The parts of a formula with their x from the relation and the number of their line, all in em.
    private func broken(_ formula: MathFormula, room: CGFloat) -> [(MathLayout, CGFloat, Int)] {
        let gap = MathRenderer.relationGap
        var parts: [(MathLayout, CGFloat, Int)] = formula.lead.width > 0 ? [(formula.lead, -gap - formula.lead.width, 0)] : []
        var (x, line): (CGFloat, Int) = (0, 0)
        for part in formula.tail {
            if x > 0, x + part.width + MathRenderer.displayWeight > room + 0.001 { (x, line) = (0, line + 1) }
            parts.append((part, x, line))
            x += part.width + gap
        }
        return parts
    }

    private func stacked(_ parts: [(MathLayout, CGFloat, Int)], em: CGFloat, left: CGFloat, relation: CGFloat?) -> RowBox {
        let edge = MathRenderer.displayWeight / 2 * em
        var formulas: [Formula] = []
        var y: CGFloat = 0
        for line in 0 ... (parts.map(\.2).max() ?? 0) {
            let row = parts.filter { $0.2 == line }
            if line > 0 { y += Metrics.betweenParts * em }
            let baseline = y + (row.map(\.0.ascent).max() ?? 0) * em + edge
            formulas += row.map { Formula(layout: $0.0, origin: CGPoint(x: left + $0.1 * em + (relation == nil ? edge : 0), y: baseline), em: em) }
            y = baseline + (row.map(\.0.descent).max() ?? 0) * em + edge
        }
        return RowBox(formulas: formulas, relation: relation, contentHeight: y)
    }

    /// LaTeX that cannot be read is set as words, which wrap.
    private func plain(_ line: MathBoardLine, _ attempt: MathAttempt, width: CGFloat) -> RowBox {
        let scale = attempt.em * Metrics.plainScale
        let text = LabelText(MathRenderer.readable(line.line.latex).replacing("$", with: ""), type: .node(.step), width: width / scale, isCentered: false)
        let words = LaidOutMathBoard.Words(text: text, corner: .zero, scale: scale)
        return RowBox(words: words, contentHeight: words.frame.height)
    }
}

// MARK: - Placing

extension MathPage {
    func margin(of arrangement: Arrangement) -> CGFloat? { arrangement.notesLeft.map { area.minX + $0 - Metrics.besideMargin } }

    /// Rows from the top down.
    func placed(_ arrangement: Arrangement) -> [LaidOutMathBoard.Row] {
        let notes = arrangement.rows.compactMap { row in row.note.map { (arrangement.notesLeft ?? noteInset(of: row)) + $0.frame.width } }
        let width = min(area.width, max(arrangement.rows.map(\.right).max() ?? 0, notes.max() ?? 0))
        let tops = arrangement.rows.reduce(into: [area.minY]) { $0.append($0[$0.count - 1] + $1.height) }
        return zip(arrangement.rows, tops).enumerated().map { index, item in
            let frame = CGRect(x: area.minX, y: item.1, width: width, height: item.0.height)
            return placed(item.0, id: "\(index + 1)", in: frame, notesLeft: arrangement.notesLeft)
        }
    }

    /// The left side of a reason under its line: that of the line, as far to the right as it fits.
    private func noteInset(of box: RowBox) -> CGFloat {
        max(0, min(box.formulas.map(\.frame.minX).min() ?? 0, area.width - (box.note?.frame.width ?? 0)))
    }

    private func placed(_ box: RowBox, id: String, in frame: CGRect, notesLeft: CGFloat?) -> LaidOutMathBoard.Row {
        let note = box.note?.frame.size ?? .zero
        let gap = isNarrow && box.note != nil ? min(6, frame.height * 0.08) : 0
        let content = box.contentHeight + (isNarrow ? note.height + gap : 0)
        let top = CGPoint(x: frame.minX, y: frame.midY - content / 2)
        let corner = notesLeft.map { CGPoint(x: frame.minX + $0, y: frame.midY - note.height / 2) }
            ?? CGPoint(x: frame.minX + noteInset(of: box), y: top.y + box.contentHeight + gap)
        return LaidOutMathBoard.Row(
            id: id, frame: frame, formulas: box.formulas.map { $0.moved(by: top) }, relation: box.relation.map { $0 + frame.minX },
            words: box.words?.moved(by: top), note: box.note?.moved(by: corner)
        )
    }
}
