import CoreGraphics
import WispMath

/// More lines under the ones that are there: in the same type, with the same place for relations and reasons.
extension LaidOutMathBoard {
    /// Where the margin is on a board that goes on later, as a share of its paper: the lines of most proofs fit to the left of it, and
    /// a reason of a few words to the right.
    fileprivate static let marginShare: CGFloat = 0.58

    /// The board with its margin at least that far to the right, as long as the reasons still fit on the paper.
    func leavingRoom(on width: CGFloat) -> LaidOutMathBoard {
        guard let margin, let edge = rows.first?.frame.minX else { return self }
        let end = rows.compactMap(\.note?.frame.maxX).max() ?? margin
        let offset = min(width * Self.marginShare - margin, width - edge - end).rounded(.down)
        guard offset > 0 else { return self }
        let right = max(rows.map(\.frame.maxX).max() ?? 0, end + offset)
        return LaidOutMathBoard(
            board: board, size: CGSize(width: max(size.width, right + edge), height: size.height), room: room,
            rows: rows.map { $0.withNote(movedBy: offset, endingAt: right) }, margin: margin + offset, em: em
        )
    }

    /// Nil when the new lines do not fit, or when `longer` is not this board with more lines.
    func continued(with longer: MathBoard, upTo size: CGSize) -> LaidOutMathBoard? {
        let isLonger = longer.title == board.title && longer.lines.starts(with: board.lines)
        guard isLonger, let first = rows.first, let last = rows.last else { return nil }
        let edge = first.frame.minX
        let place = CGRect(x: edge, y: last.frame.maxY, width: size.width - edge * 2, height: size.height - edge - last.frame.maxY)
        guard place.width > 0 else { return nil }
        let paper = min(room.width, size.width)
        let sheet = MathContinuation(of: self, in: place, usual: paper - edge * 2, lines: MathBoardLine.lines(of: longer))
        guard let new = sheet.rows() else { return nil }
        let bottom = new.last?.frame.maxY ?? last.frame.maxY
        guard bottom <= place.maxY + 0.01 || new.isEmpty else { return nil }
        let right = new.map(\.frame.maxX).max() ?? 0
        let column = new.isEmpty ? nil : sheet.notesLeft.map { edge + $0 - MathPage.Metrics.besideMargin }
        return LaidOutMathBoard(
            board: longer,
            size: CGSize(width: max(self.size.width, (right + edge).rounded(.up)), height: max(self.size.height, (bottom + edge).rounded(.up))),
            room: room, rows: rows + new, margin: margin ?? column, em: em
        )
    }
}

private extension MathBoardLine {
    /// Arrows that start a line are all as long as the longest, as on any board.
    static func lines(of board: MathBoard) -> [MathBoardLine] {
        let lines = board.lines.map { MathBoardLine($0) }
        guard let longest = lines.compactMap(\.formula.arrow).max() else { return lines }
        return board.lines.map { MathBoardLine($0, arrowWidth: longest) }
    }
}

/// Finds places for the lines that are new. All x are counted from the left edge of the lines.
private struct MathContinuation {
    private typealias Metrics = MathPage.Metrics
    /// A line that has to be set smaller than this is no help. The whole board then needs another layout.
    private static let smallest: CGFloat = 12
    /// How close a line may come to the margin that is there. Any closer, and the margin makes way for it.
    private static let besideMargin: CGFloat = 8
    /// A column of reasons has at least this much room, or they go under their lines.
    private static let narrowestNotes: CGFloat = 120

    /// Under the lines that are there.
    private let area: CGRect
    /// The width that the board had so far.
    private let usual: CGFloat
    private let lines: [MathBoardLine]
    private let firstNumber: Int
    private let em: CGFloat
    /// Where the relations are.
    private let anchor: CGFloat
    /// Where the reasons start, or nil when they go under their lines.
    let notesLeft: CGFloat?

    init(of old: LaidOutMathBoard, in area: CGRect, usual: CGFloat, lines all: [MathBoardLine]) {
        let lines = Array(all.dropFirst(old.rows.count))
        let lead = (lines.map(\.leadWidth).max() ?? 0) * old.em
        let anchor = old.rows.lazy.compactMap(\.relation).first.map { $0 - area.minX } ?? min(lead, area.width * Metrics.widestLead)
        (self.area, self.usual, self.lines, firstNumber) = (area, min(usual, area.width), lines, old.rows.count + 1)
        (em, self.anchor) = (old.em, anchor)
        let first = Self.newColumn(beside: old, lines, in: area, from: usual * LaidOutMathBoard.marginShare, anchor: anchor)
        notesLeft = old.margin.map { $0 + Metrics.besideMargin - area.minX } ?? first
    }

    /// The first reasons of a board stand to the right of everything, if there is room.
    private static func newColumn(
        beside old: LaidOutMathBoard, _ lines: [MathBoardLine], in area: CGRect, from start: CGFloat, anchor: CGFloat
    ) -> CGFloat? {
        guard !old.rows.contains(where: { $0.note != nil }), lines.contains(where: { !$0.line.note.isEmpty }) else { return nil }
        let widths = old.rows.map { $0.math.maxX - area.minX } + lines.map { $0.naturalWidth(em: old.em, anchor: max(anchor, $0.leadWidth * old.em)) }
        let left = max((widths.max() ?? 0) + Metrics.besideMargin, start) + Metrics.besideMargin
        return area.width >= Metrics.narrow && area.width - left >= narrowestNotes ? left : nil
    }

    /// In the width that the board had so far if that is enough, and otherwise in all there is. Nil when a line has no room.
    func rows() -> [LaidOutMathBoard.Row]? {
        let known = lines.compactMap { box($0, width: usual) ?? box($0, width: area.width) ?? smaller($0) }
        guard known.count == lines.count else { return nil }
        let widest = known.filter { !$0.isBeside }.compactMap { $0.note?.size.width }.max() ?? 0
        let page = MathPage(area: area, isSettled: false)
        let placed = page.placed(.init(
            attempt: MathAttempt(em: em), rows: known, notesLeft: notesLeft, indent: anchor + widest <= area.width ? anchor : 0
        ))
        return placed.enumerated().map { $1.numbered(firstNumber + $0) }
    }

    /// Aligned with the others, then broken at its relations, then with its left side on a line of its own.
    private var attempts: [MathAttempt] {
        [MathAttempt(em: em), MathAttempt(em: em, breaksLines: true), MathAttempt(em: em, breaksLines: true, hangsLines: true)]
    }

    /// Beside the column of reasons if it fits there. A longer line runs across, with its reason underneath, before it gives up
    /// its alignment.
    private func box(_ line: MathBoardLine, width: CGFloat) -> MathRowBox? {
        let beside = notesLeft.map { ($0 - Metrics.besideMargin - Self.besideMargin, true) }
        for attempt in attempts {
            for (room, isBeside) in [beside, (width, false)].compactMap({ $0 }) where room > 0 {
                guard let set = MathLineSetter(width: room, anchor: anchor, attempt: attempt).set(line) else { continue }
                return MathRowBox(set, note: note(of: line.line, isBeside: isBeside), isBeside: isBeside, em: em)
            }
        }
        return nil
    }

    /// Too long at any price, so this line alone is set smaller. It may leave the others' alignment to make room for its left side.
    private func smaller(_ line: MathBoardLine) -> MathRowBox? {
        let anchor = max(anchor, min(line.leadWidth * em, area.width * Metrics.widestLead))
        let setter = MathLineSetter(width: area.width, anchor: anchor, attempt: MathAttempt(em: em, breaksLines: true, shrinksLines: true))
        guard let set = setter.set(line), set.formulas.allSatisfy({ $0.em >= min(em, Self.smallest) }) else { return nil }
        return MathRowBox(set, note: note(of: line.line, isBeside: false), isBeside: false, em: em)
    }

    private func note(of line: MathBoard.Line, isBeside: Bool) -> MathRowBox.Words? {
        guard !line.note.isEmpty else { return nil }
        let scale = MathAttempt(em: em).noteScale
        let share = area.width * (area.width < Metrics.narrow ? 1 : Metrics.notesShare)
        let width = isBeside ? min(share, max(usual - (notesLeft ?? 0), Self.narrowestNotes)) : share
        // Balanced, as a label that is centered would be, but set flush left.
        let measured = LabelText(line.note, type: .node(.note), width: width / scale, isCentered: true)
        let text = LabelText(line.note, type: .node(.note), width: measured.size.width + 1, isCentered: false)
        return .init(text: text, scale: min(scale, width / max(text.size.width, 1)))
    }
}

private extension LaidOutMathBoard.Row {
    func withNote(movedBy offset: CGFloat, endingAt right: CGFloat) -> LaidOutMathBoard.Row {
        LaidOutMathBoard.Row(
            id: id, frame: CGRect(x: frame.minX, y: frame.minY, width: right - frame.minX, height: frame.height), formulas: formulas,
            relation: relation, words: words, note: note?.moved(by: CGPoint(x: offset, y: 0))
        )
    }

    func numbered(_ number: Int) -> LaidOutMathBoard.Row {
        LaidOutMathBoard.Row(id: String(number), frame: frame, formulas: formulas, relation: relation, words: words, note: note)
    }
}
