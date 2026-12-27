import CoreGraphics
import Foundation

/// Turns a math board into geometry. A pure function, so it can run off the main thread, which is where it belongs the
/// first time: it typesets every line.
///
/// Lines align at their main relation. Reasons stand in a column of color on the right, or under their line on a narrow
/// board. While a board streams in, its type keeps one size until that no longer fits. A settled board grows to fill its area.
///
/// On the main thread, before the font is loaded, it returns at once with only the title. `isProvisional` says so, and
/// `MathBoardView` brings in the lines by itself a moment later.
public enum MathBoardLayout {
    /// `theme` only decides which colors are made ready to draw.
    public static func layout(_ board: MathBoard, in size: CGSize, isSettled: Bool = false, theme: MathTheme = .light) -> LaidOutMathBoard {
        let isTooEarly = Thread.isMainThread && !MathRenderer.isWarm
        if isTooEarly { MathEngine.shared.startWarming() }
        let page = MathPage(board, size: size)
        guard let page, !isTooEarly else {
            return LaidOutMathBoard(board: board, size: size, isSettled: isSettled, isProvisional: isTooEarly, title: page?.title, rows: [], notes: nil, em: 0)
        }
        let lines = board.lines.map { MathBoardLine($0) }
        let fit = attempts(isSettled: isSettled, scale: page.typeScale).lazy.compactMap { page.arranged(lines, $0) }.first
            ?? page.squeezed(lines)
        let laidOut = LaidOutMathBoard(
            board: board, size: size, isSettled: isSettled, isProvisional: false,
            title: page.title, rows: page.placed(fit, isSettled: isSettled), notes: fit.notesWidth > 0 ? page.notesFrame(width: fit.notesWidth) : nil,
            em: fit.attempt.em
        )
        laidOut.prepare(theme)
        return laidOut
    }

    /// The same, off the main thread and with the font loaded.
    public static func layoutInBackground(
        _ board: MathBoard, in size: CGSize, isSettled: Bool = false, theme: MathTheme = .light
    ) async -> LaidOutMathBoard {
        await MathRenderer.warmUp()
        return await Task.detached(priority: .userInitiated) { layout(board, in: size, isSettled: isSettled, theme: theme) }.value
    }

    /// From the most to the least comfortable: large type, then lines broken at their relations, then small type.
    private static func attempts(isSettled: Bool, scale: CGFloat) -> [MathAttempt] {
        let largest: CGFloat = isSettled ? 60 : 44
        func sizes(from start: CGFloat, to end: CGFloat) -> [CGFloat] { stride(from: start, through: end, by: -2).map { $0 * scale } }
        return sizes(from: largest, to: 32).map { MathAttempt(em: $0) }
            + sizes(from: 40, to: 26).map { MathAttempt(em: $0, breaksLines: true) }
            + sizes(from: 30, to: 14).map { MathAttempt(em: $0, breaksLines: true, shrinksLines: true) }
    }
}

/// One way to set a board.
struct MathAttempt {
    let em: CGFloat
    var breaksLines = false
    /// Lines that are too wide are set smaller than the others.
    var shrinksLines = false

    /// Few sizes, so that text is measured once.
    var noteSize: CGFloat { em >= 44 ? 24 : em >= 32 ? 21 : em >= 24 ? 17 : 13 }
}

struct MathBoardLine {
    let line: MathLine
    let formula: MathFormula

    init(_ line: MathLine) {
        self.line = line
        formula = MathEngine.shared.formula(line.latex, isDisplay: true)
    }

    var leadWidth: CGFloat { formula.tail.isEmpty || formula.lead.width == 0 ? 0 : formula.lead.width + MathComposer.Metrics.relationGap }
}

private extension LaidOutMathBoard {
    func prepare(_ theme: MathTheme) {
        for color in Set([theme.ink, theme.onAccent]) {
            title?.block.prepare(color)
            for formula in rows.flatMap(\.formulas) { formula.layout.prepare(color) }
            for words in rows.compactMap(\.words) { words.block.prepare(color) }
        }
        for color in Set([theme.noteInk, theme.onAccent]) {
            for note in rows.compactMap(\.note) { note.block.prepare(color) }
        }
    }
}
