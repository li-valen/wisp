import CoreGraphics
import WispMath

/// Turns the lines of a math board into geometry. A pure function, so it can run off the main thread, which is where it
/// belongs the first time: it typesets every line.
///
/// Lines align at their main relation. Reasons stand on the right of a drawn margin, or under their line on a narrow board.
/// While a board streams in, its type keeps one size until that no longer fits.
public enum MathBoardLayout {
    private enum Size {
        static let natural: CGFloat = 26
        static let largest: CGFloat = 32
        /// From here on, long lines are broken at their relations before anything gets smaller.
        static let comfortable: CGFloat = 20
        /// Below this, the left side of a line goes on a line of its own before anything gets smaller.
        static let steady: CGFloat = 18
        static let readable: CGFloat = 16
        static let smallest: CGFloat = 9
    }

    /// Smaller formulas are hard to read, so a board that has only those asks for more room.
    static let readableSize = Size.readable

    public static func layout(_ board: MathBoard, in size: CGSize) -> LaidOutMathBoard { layout(board, in: size, isSettled: false) }

    static func layout(_ board: MathBoard, in size: CGSize, isSettled: Bool) -> LaidOutMathBoard {
        let page = MathPage(area: Page(size: size, title: board.title).area, isSettled: isSettled)
        guard !page.area.isEmpty else { return LaidOutMathBoard(board: board, size: size, room: size, rows: [], margin: nil, em: 0) }
        let lines = lines(of: board)
        let notes = MathNotes(board.lines)
        let fit = attempts(from: isSettled ? Size.largest : Size.natural).lazy.compactMap { page.arranged(lines, $0, notes) }.first
            ?? page.squeezed(lines, from: Size.smallest, notes)
        return LaidOutMathBoard(board: board, size: size, room: size, rows: page.placed(fit), margin: page.margin(of: fit), em: fit.attempt.em)
    }

    /// Lines that start with an arrow, such as the steps of a reduction, get arrows of one length. What comes after them then
    /// starts at the same place, and the eye can run down a column.
    private static func lines(of board: MathBoard) -> [MathBoardLine] {
        let lines = board.lines.map { MathBoardLine($0) }
        let arrows = lines.compactMap(\.formula.arrow)
        guard arrows.count > 1, let longest = arrows.max() else { return lines }
        return board.lines.map { MathBoardLine($0, arrowWidth: longest) }
    }

    /// From the most to the least comfortable: large type, then lines broken at their relations, then left sides on lines of
    /// their own, then small type.
    private static func attempts(from largest: CGFloat) -> [MathAttempt] {
        func sizes(_ start: CGFloat, _ end: CGFloat) -> [CGFloat] { Array(stride(from: start, through: end, by: -1)) }
        return sizes(largest, Size.comfortable).map { MathAttempt(em: $0) }
            + sizes(largest, Size.steady).map { MathAttempt(em: $0, breaksLines: true) }
            + sizes(largest, Size.readable).map { MathAttempt(em: $0, breaksLines: true, hangsLines: true) }
            + sizes(Size.steady, Size.readable).map { MathAttempt(em: $0, breaksLines: true) }
            + sizes(Size.comfortable, Size.smallest).map { MathAttempt(em: $0, breaksLines: true, shrinksLines: true) }
    }
}
