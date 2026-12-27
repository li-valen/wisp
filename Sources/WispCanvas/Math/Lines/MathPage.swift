import CoreGraphics
import WispMath

/// How lines are set into the area of a board.
struct MathPage {
    enum Metrics {
        /// Below this width, reasons go under their lines.
        static let narrow: CGFloat = 430
        static let notesShare: CGFloat = 0.34
        /// Where the reasons start at least while a board grows, so that they rarely have to move for a longer line.
        static let notesStart: CGFloat = 0.22
        /// Between the longest line and the margin, and between the margin and the reasons.
        static let besideMargin: CGFloat = 26
        /// A line that is longer than the usual one by this factor does not push the reasons of all others away.
        static let longLine: CGFloat = 1.5
        /// A very long left side must not push everything else off the board.
        static let widestLead: CGFloat = 0.55
    }

    struct Arrangement {
        let attempt: MathAttempt
        let rows: [MathRowBox]
        /// The left side of the reasons, or nil when they are under their lines.
        let notesLeft: CGFloat?
        /// Where a reason under its line starts. The same for all of them.
        let indent: CGFloat
        var height: CGFloat { rows.reduce(0) { $0 + $1.height } }
    }

    /// The room under the title.
    let area: CGRect
    let isSettled: Bool

    private var isNarrow: Bool { area.width < Metrics.narrow }

    // MARK: Fitting

    /// The board set this way, or nil when it does not fit.
    func arranged(_ lines: [MathBoardLine], _ attempt: MathAttempt, _ notes: MathNotes) -> Arrangement? {
        let arrangement = arrangement(lines, attempt, notes.scaled(attempt.noteScale) { note(of: $0, scale: attempt.noteScale) })
        return arrangement.map { $0.height <= area.height + 0.01 } == true ? arrangement : nil
    }

    /// When nothing fits, the smallest type is scaled down until it does.
    func squeezed(_ lines: [MathBoardLine], from smallest: CGFloat, _ notes: MathNotes) -> Arrangement {
        let sizes = (0 ..< 40).lazy.map { smallest * pow(0.8, CGFloat($0)) }
        return sizes.compactMap { arranged(lines, MathAttempt(em: $0, breaksLines: true, shrinksLines: true), notes) }.first
            ?? Arrangement(attempt: MathAttempt(em: smallest), rows: [], notesLeft: nil, indent: 0)
    }

    private func arrangement(_ lines: [MathBoardLine], _ attempt: MathAttempt, _ notes: [MathRowBox.Words?]) -> Arrangement? {
        let lead = (lines.map(\.leadWidth).max() ?? 0) * attempt.em
        // A board that is too narrow for both sides puts the left one on a line of its own.
        let most = attempt.hangsLines ? MathLineSetter.hangingIndent * attempt.em : lead
        let anchor = attempt.shrinksLines ? min(most, area.width * Metrics.widestLead) : most
        let column = column(for: lines, notes, attempt, anchor: anchor)
        let notesWidth = column.isEmpty ? 0 : (column.compactMap { notes[$0]?.size.width }.max() ?? 0) + Metrics.besideMargin * 2
        let widest = (indices(lines).compactMap { notes[$0]?.size.width }.max() ?? 0)
        let indent = anchor + widest <= area.width ? anchor : 0
        var rows: [MathRowBox] = []
        for index in indices(lines) {
            let isBeside = column.contains(index)
            let setter = MathLineSetter(width: area.width - (isBeside ? notesWidth : 0), anchor: anchor, attempt: attempt)
            guard let line = setter.set(lines[index]) else { return nil }
            rows.append(MathRowBox(line, note: notes[index], isBeside: isBeside, em: attempt.em))
        }
        let right = zip(indices(lines), rows).filter { column.contains($0.0) }.map(\.1.line.right).max() ?? 0
        let least = isSettled ? 0 : min(area.width * Metrics.notesStart, area.width - notesWidth)
        let notesLeft = column.isEmpty ? nil : max(right, least) + Metrics.besideMargin * 2
        return Arrangement(attempt: attempt, rows: rows, notesLeft: notesLeft, indent: indent)
    }

    private func indices(_ lines: [MathBoardLine]) -> [Int] { Array(lines.indices) }

    /// The lines that share a column of reasons to their right. Empty when the reasons go under their lines: on a narrow board,
    /// and on a finished one with a single reason, which would hold a third of the sheet open. A line much longer than the
    /// usual one stays out of the column too and carries its reason underneath.
    private func column(for lines: [MathBoardLine], _ notes: [MathRowBox.Words?], _ attempt: MathAttempt, anchor: CGFloat) -> Set<Int> {
        let all = Set(lines.indices)
        guard !isNarrow, notes.contains(where: { $0 != nil }) else { return [] }
        guard isSettled else { return all }
        guard notes.filter({ $0 != nil }).count > 1 else { return [] }
        let widths = lines.map { $0.naturalWidth(em: attempt.em, anchor: anchor) }
        let usual = widths.sorted()[widths.count / 2]
        let short = all.filter { widths[$0] <= usual * Metrics.longLine }
        return short.contains { notes[$0] != nil } ? short : all
    }

    private func note(of line: MathBoard.Line, scale: CGFloat) -> MathRowBox.Words? {
        guard !line.note.isEmpty else { return nil }
        let width = isNarrow ? area.width : area.width * Metrics.notesShare
        // Balanced, as a label that is centered would be, but set flush left.
        let measured = LabelText(line.note, type: .node(.note), width: width / scale, isCentered: true)
        let text = LabelText(line.note, type: .node(.note), width: measured.size.width + 1, isCentered: false)
        return .init(text: text, scale: min(scale, width / max(text.size.width, 1)))
    }
}

/// The reasons of a board as type. A board is tried in dozens of sizes, and its reasons only come in four, so each is set once.
final class MathNotes {
    private let lines: [MathBoard.Line]
    private var known: [CGFloat: [MathRowBox.Words?]] = [:]

    init(_ lines: [MathBoard.Line]) { self.lines = lines }

    func scaled(_ scale: CGFloat, _ make: (MathBoard.Line) -> MathRowBox.Words?) -> [MathRowBox.Words?] {
        if let notes = known[scale] { return notes }
        let notes = lines.map(make)
        known[scale] = notes
        return notes
    }
}

// MARK: - Placing

extension MathPage {
    func margin(of arrangement: Arrangement) -> CGFloat? { arrangement.notesLeft.map { area.minX + $0 - Metrics.besideMargin } }

    /// Rows from the top down.
    func placed(_ arrangement: Arrangement) -> [LaidOutMathBoard.Row] {
        let rights = arrangement.rows.flatMap { row -> [CGFloat] in
            let left = row.isBeside ? arrangement.notesLeft ?? 0 : arrangement.indent
            return [row.line.right] + (row.note.map { [left + $0.size.width] } ?? [])
        }
        let width = min(area.width, rights.max() ?? 0)
        let tops = arrangement.rows.reduce(into: [area.minY]) { $0.append($0[$0.count - 1] + $1.height) }
        return zip(arrangement.rows, tops).enumerated().map { index, item in
            let (box, frame) = (item.0, CGRect(x: area.minX, y: item.1, width: width, height: item.0.height))
            let top = CGPoint(x: frame.minX, y: frame.minY + box.lineTop)
            let left = box.isBeside ? arrangement.notesLeft ?? 0 : arrangement.indent
            return LaidOutMathBoard.Row(
                id: "\(index + 1)", frame: frame, formulas: box.line.formulas.map { $0.moved(by: top) },
                relation: box.line.relation.map { $0 + frame.minX }, words: box.line.words?.moved(by: top),
                note: box.note.map { LaidOutMathBoard.Words(text: $0.text, corner: CGPoint(x: frame.minX + left, y: frame.minY + box.noteTop), scale: $0.scale) }
            )
        }
    }
}
