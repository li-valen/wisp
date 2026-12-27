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
        static let readable: CGFloat = 16
        static let smallest: CGFloat = 9
    }

    /// Smaller formulas are hard to read, so a board that has only those asks for more room.
    static let readableSize = Size.readable

    public static func layout(_ board: MathBoard, in size: CGSize) -> LaidOutMathBoard { layout(board, in: size, isSettled: false) }

    static func layout(_ board: MathBoard, in size: CGSize, isSettled: Bool) -> LaidOutMathBoard {
        let page = MathPage(area: Page(size: size, title: board.title).area, isSettled: isSettled)
        guard !page.area.isEmpty else { return LaidOutMathBoard(board: board, size: size, room: size, rows: [], margin: nil, em: 0) }
        let lines = board.lines.map { MathBoardLine($0) }
        let fit = attempts(from: isSettled ? Size.largest : Size.natural).lazy.compactMap { page.arranged(lines, $0) }.first
            ?? page.squeezed(lines, from: Size.smallest)
        return LaidOutMathBoard(board: board, size: size, room: size, rows: page.placed(fit), margin: page.margin(of: fit), em: fit.attempt.em)
    }

    /// From the most to the least comfortable: large type, then lines broken at their relations, then small type.
    private static func attempts(from largest: CGFloat) -> [MathAttempt] {
        func sizes(_ start: CGFloat, _ end: CGFloat) -> [CGFloat] { Array(stride(from: start, through: end, by: -1)) }
        return sizes(largest, Size.comfortable).map { MathAttempt(em: $0) }
            + sizes(largest, Size.readable).map { MathAttempt(em: $0, breaksLines: true) }
            + sizes(Size.comfortable, Size.smallest).map { MathAttempt(em: $0, breaksLines: true, shrinksLines: true) }
    }
}

/// One way to set a board.
struct MathAttempt {
    let em: CGFloat
    var breaksLines = false
    /// Lines that are too wide are set smaller than the others.
    var shrinksLines = false

    /// The size of the reasons, where 1 is that of any note. In few steps, so that text is measured once.
    var noteScale: CGFloat { em >= 28 ? 1.2 : em >= 22 ? 1.1 : em >= 16 ? 1 : 0.8 }
}

struct MathBoardLine {
    let line: MathBoard.Line
    let formula: MathFormula

    init(_ line: MathBoard.Line) {
        self.line = line
        formula = MathRenderer.formula(line.latex)
    }

    var leadWidth: CGFloat { formula.tail.isEmpty || formula.lead.width == 0 ? 0 : formula.lead.width + MathRenderer.relationGap }
}
