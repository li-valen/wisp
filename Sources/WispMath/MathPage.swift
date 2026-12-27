import CoreGraphics

/// The parts of a math board, and how lines are set into them.
struct MathPage {
    private enum Metrics {
        static let margin: CGFloat = 24
        static let titleHeight: CGFloat = 48
        static let underTitle: CGFloat = 14
        static let titleSize: CGFloat = 46
        /// Below this width, notes go under their lines.
        static let narrow: CGFloat = 560
        static let notesShare: CGFloat = 0.32
        /// Where the column of notes starts when the formulas are short.
        static let notesStart: CGFloat = 0.58
        /// Less height than this under the last line would look like a mistake.
        static let smallestRest: CGFloat = 0.22
        /// Above and below a line, in em.
        static let rowPadding: CGFloat = 0.34
        static let largestExtraPadding: CGFloat = 1.6
        static let betweenParts: CGFloat = 0.4
        static let plainSize: CGFloat = 0.72
    }

    /// One line, with y counted from the top of its content.
    struct RowBox {
        var formulas: [LaidOutMathBoard.Formula] = []
        var words: MathTextBlock?
        var note: MathTextBlock?
        var relation: CGFloat?
        /// Of the formulas or words alone.
        var contentHeight: CGFloat = 0
        var height: CGFloat = 0
    }

    struct Arrangement {
        let attempt: MathAttempt
        let rows: [RowBox]
        let notesWidth: CGFloat
        var height: CGFloat { rows.reduce(0) { $0 + $1.height } }
    }

    let title: LaidOutMathBoard.Words?
    /// Type is smaller on a small board.
    let typeScale: CGFloat
    private let size: CGSize
    private let margin: CGFloat
    private let top: CGFloat

    private var isNarrow: Bool { size.width < Metrics.narrow }
    private var room: CGFloat { size.height - top }

    /// Nil when there is no room for anything.
    init?(_ board: MathBoard, size: CGSize) {
        guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1 else { return nil }
        self.size = size
        margin = min(Metrics.margin, min(size.width, size.height) * 0.06)
        typeScale = max(0.3, min(1, max(size.width / 640, size.height / 640)))
        guard !board.title.isEmpty else { (title, top) = (nil, 0); return }
        let height = min(Metrics.titleHeight, size.height * 0.18)
        let block = MathText.block(board.title, MathTypeface(size: Metrics.titleSize, weight: .black), width: 100_000)
        let fit = min(1, (size.width - margin * 2) / max(block.size.width, 1), height / max(block.size.height, 1))
        title = .init(block: block, corner: CGPoint(x: margin, y: margin + (height - block.size.height * fit) / 2), scale: fit)
        top = margin + height + Metrics.underTitle * height / Metrics.titleHeight
    }

    func notesFrame(width: CGFloat) -> CGRect { CGRect(x: size.width - width, y: top, width: width, height: room) }

    // MARK: Fitting

    /// The board set this way, or nil when it does not fit.
    func arranged(_ lines: [MathBoardLine], _ attempt: MathAttempt) -> Arrangement? {
        let arrangement = arrangement(lines, attempt)
        return arrangement.map { $0.height <= room + 0.01 } == true ? arrangement : nil
    }

    /// When nothing fits, the smallest type is scaled down until it does.
    func squeezed(_ lines: [MathBoardLine]) -> Arrangement {
        var em = 14 * typeScale
        for _ in 0..<40 {
            if let fit = arranged(lines, MathAttempt(em: em, breaksLines: true, shrinksLines: true)) { return fit }
            em *= 0.8
        }
        return Arrangement(attempt: MathAttempt(em: em), rows: [], notesWidth: 0)
    }

    private func arrangement(_ lines: [MathBoardLine], _ attempt: MathAttempt) -> Arrangement? {
        let notesWidth = isNarrow ? 0 : self.notesWidth(lines, attempt)
        let width = size.width - margin * 2 - notesWidth
        guard width > 0 else { return nil }
        let lead = (lines.map(\.leadWidth).max() ?? 0) * attempt.em
        // A very long left side must not push everything else off the board.
        let anchor = attempt.shrinksLines ? min(lead, width * 0.55) : lead
        var rows: [RowBox] = []
        for line in lines {
            guard let content = content(line, attempt, width: width, anchor: anchor) else { return nil }
            rows.append(row(content, line, attempt, notesWidth: notesWidth, width: width))
        }
        return Arrangement(attempt: attempt, rows: rows, notesWidth: roomy(rows, notesWidth: notesWidth))
    }

    /// The column moves towards short formulas, so that a reason is never far from its line.
    private func roomy(_ rows: [RowBox], notesWidth: CGFloat) -> CGFloat {
        guard notesWidth > 0 else { return 0 }
        let right = rows.flatMap(\.formulas).map(\.frame.maxX).max() ?? 0
        let words = rows.compactMap(\.words).map { margin + $0.size.width }.max() ?? 0
        return max(notesWidth, min(size.width * (1 - Metrics.notesStart), size.width - max(right, words) - margin * 1.5))
    }

    private func notesWidth(_ lines: [MathBoardLine], _ attempt: MathAttempt) -> CGFloat {
        let widest = lines.filter { !$0.line.note.isEmpty }.map { noteBlock($0, attempt, width: size.width * Metrics.notesShare).size.width }.max()
        return widest.map { $0 + margin * 2 } ?? 0
    }

    private func noteBlock(_ line: MathBoardLine, _ attempt: MathAttempt, width: CGFloat) -> MathTextBlock {
        MathText.block(line.line.note, MathTypeface(size: attempt.noteSize, weight: .heavy), width: width, isBalanced: true)
    }

    private func row(_ content: RowBox, _ line: MathBoardLine, _ attempt: MathAttempt, notesWidth: CGFloat, width: CGFloat) -> RowBox {
        var row = content
        row.note = line.line.note.isEmpty ? nil : noteBlock(line, attempt, width: isNarrow ? width : notesWidth - margin * 2 + 0.5)
        let note = row.note?.size.height ?? 0
        let padding = Metrics.rowPadding * attempt.em
        // Every line is at least as tall as one with capitals, so short lines keep an even rhythm.
        let content = max(row.contentHeight, attempt.em * 0.9)
        row.height = padding * 2 + (isNarrow ? content + (note > 0 ? note + padding / 2 : 0) : max(content, note))
        return row
    }

    // MARK: One line

    private func content(_ line: MathBoardLine, _ attempt: MathAttempt, width: CGFloat, anchor: CGFloat) -> RowBox? {
        let formula = line.formula
        if formula.isPlain { return plain(line, attempt, width: width) }
        let edge = MathRenderer.standardWeight
        guard !formula.tail.isEmpty else {
            let natural = (formula.lead.width + edge) * attempt.em
            guard natural <= width || attempt.shrinksLines else { return nil }
            return stacked([(formula.lead, 0, 0)], em: attempt.em * min(1, width / natural), left: 0, relation: nil)
        }
        let widest = (formula.tail.map(\.width).max() ?? 0) + edge
        let whole = formula.tail.reduce(-MathComposer.Metrics.relationGap) { $0 + $1.width + MathComposer.Metrics.relationGap } + edge
        let needed = attempt.breaksLines ? widest : whole
        let fit = min(1, (width - anchor) / (needed * attempt.em), line.leadWidth > 0 ? anchor / (line.leadWidth * attempt.em) : 1)
        guard fit >= 0.999 || attempt.shrinksLines else { return nil }
        let em = attempt.em * min(1, fit)
        return stacked(broken(formula, em: em, room: (width - anchor) / em), em: em, left: anchor, relation: margin + anchor)
    }

    /// The parts of a formula with their x from the relation and the number of their line, all in em.
    private func broken(_ formula: MathFormula, em: CGFloat, room: CGFloat) -> [(MathLayout, CGFloat, Int)] {
        let gap = MathComposer.Metrics.relationGap
        var parts: [(MathLayout, CGFloat, Int)] = formula.lead.width > 0 ? [(formula.lead, -gap - formula.lead.width, 0)] : []
        var (x, line): (CGFloat, Int) = (0, 0)
        for part in formula.tail {
            if x > 0, x + part.width + MathRenderer.standardWeight > room + 0.001 { (x, line) = (0, line + 1) }
            parts.append((part, x, line))
            x += part.width + gap
        }
        return parts
    }

    private func stacked(_ parts: [(MathLayout, CGFloat, Int)], em: CGFloat, left: CGFloat, relation: CGFloat?) -> RowBox {
        let edge = MathRenderer.standardWeight / 2 * em
        var box = RowBox(relation: relation)
        var y: CGFloat = 0
        for line in 0...(parts.map(\.2).max() ?? 0) {
            let row = parts.filter { $0.2 == line }
            if line > 0 { y += Metrics.betweenParts * em }
            let baseline = y + (row.map(\.0.ascent).max() ?? 0) * em + edge
            box.formulas += row.map { .init(layout: $0.0, origin: CGPoint(x: margin + left + $0.1 * em + (relation == nil ? edge : 0), y: baseline), em: em) }
            y = baseline + (row.map(\.0.descent).max() ?? 0) * em + edge
        }
        box.contentHeight = y
        return box
    }

    /// LaTeX that cannot be read is set as words, which wrap.
    private func plain(_ line: MathBoardLine, _ attempt: MathAttempt, width: CGFloat) -> RowBox {
        let face = MathTypeface(size: attempt.em * Metrics.plainSize, weight: .heavy)
        let words = MathText.block(PlainMath.text(line.line.latex).replacing("$", with: ""), face, width: width)
        return RowBox(words: words, contentHeight: words.size.height)
    }
}

// MARK: - Placing

extension MathPage {
    /// Rows from the top down. A settled board shares out some of the height that is left.
    func placed(_ arrangement: Arrangement, isSettled: Bool) -> [LaidOutMathBoard.Row] {
        guard !arrangement.rows.isEmpty else { return [] }
        let count = CGFloat(arrangement.rows.count)
        let spare = max(0, room - arrangement.height) / count
        let share = min(spare, Metrics.largestExtraPadding * arrangement.attempt.em)
        let isNearlyFull = count == 1 || (spare - share) * count < size.height * Metrics.smallestRest
        let extra = isSettled ? (isNearlyFull ? spare : share) : 0
        var y = top
        return zip(arrangement.rows, 1...).map { box, number in
            let frame = CGRect(x: 0, y: y, width: size.width, height: box.height + extra)
            y = frame.maxY
            return placed(box, id: "\(number)", in: frame, notesWidth: arrangement.notesWidth)
        }
    }

    private func placed(_ box: RowBox, id: String, in frame: CGRect, notesWidth: CGFloat) -> LaidOutMathBoard.Row {
        let note = box.note?.size ?? .zero
        let gap = isNarrow && box.note != nil ? min(8, frame.height * 0.08) : 0
        let content = box.contentHeight + (isNarrow ? note.height + gap : 0)
        let top = frame.midY - content / 2
        // Under its own formula, as far to the right as it fits.
        let left = max(margin, min(box.formulas.map(\.frame.minX).min() ?? margin, size.width - margin - note.width))
        let corner = isNarrow ? CGPoint(x: left, y: top + box.contentHeight + gap) : CGPoint(x: size.width - notesWidth + margin, y: frame.midY - note.height / 2)
        return LaidOutMathBoard.Row(
            id: id, frame: frame,
            formulas: box.formulas.map { .init(layout: $0.layout, origin: CGPoint(x: $0.origin.x, y: $0.origin.y + top), em: $0.em) },
            relation: box.relation, words: box.words.map { .init(block: $0, corner: CGPoint(x: margin, y: top), scale: 1) },
            note: box.note.map { .init(block: $0, corner: corner, scale: 1) }
        )
    }
}
