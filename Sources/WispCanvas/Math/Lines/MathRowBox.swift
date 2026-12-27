import CoreGraphics
import WispMath

/// One line set as type, with y counted from its own top.
struct MathSetLine {
    var formulas: [LaidOutMathBoard.Formula] = []
    var words: LaidOutMathBoard.Words?
    var relation: CGFloat?
    let height: CGFloat
    /// The baselines of its first and its last line, which are the same unless it was broken.
    let baselines: (first: CGFloat, last: CGFloat)

    var right: CGFloat { (formulas.map(\.frame.maxX) + (words.map { [$0.frame.maxX] } ?? [])).max() ?? 0 }
}

/// A line with the reason for it, and the room that both need.
struct MathRowBox {
    struct Words {
        let text: LabelText
        let scale: CGFloat
        var size: CGSize { CGSize(width: text.size.width * scale, height: text.size.height * scale) }
        /// The middle of the small letters of the first line, and of the last one, from the top.
        var middle: CGFloat { text.middle * scale }
        var lastMiddle: CGFloat { size.height - (text.rowHeight - text.middle) * scale }
    }

    private enum Metrics {
        /// Above and below a line, in em. The ring around the line that the voice is on fits in.
        static let padding: CGFloat = 0.42
        /// Every line is at least as tall as if it had a capital and a bracket, for an even rhythm.
        static let ascent: CGFloat = 0.7
        static let descent: CGFloat = 0.24
        /// A reason underneath is counted from the baseline of its line and not from its lowest letter, so that all of them are
        /// as far away.
        static let hanging: CGFloat = 0.3
        /// Type starts a little below the top of its row, so the ring may reach into that.
        static let aboveNote: CGFloat = -2
    }

    let line: MathSetLine
    let note: Words?
    let isBeside: Bool
    let height: CGFloat
    /// From the top of the row.
    let lineTop: CGFloat
    let noteTop: CGFloat

    init(_ line: MathSetLine, note: Words?, isBeside: Bool, em: CGFloat) {
        let start = note.map { isBeside ? Self.beside(line, $0, em: em) : Self.under(line, em: em) } ?? 0
        let end = start + (note?.size.height ?? 0)
        let top = min(0, line.baselines.first - Metrics.ascent * em, start)
        let bottom = max(line.height, line.baselines.last + Metrics.descent * em, end)
        let padding = Metrics.padding * em
        (self.line, self.note, self.isBeside) = (line, note, isBeside)
        height = bottom - top + padding * 2
        lineTop = padding - top
        noteTop = lineTop + start
    }

    private static func under(_ line: MathSetLine, em: CGFloat) -> CGFloat {
        max(line.height, line.baselines.last + Metrics.hanging * em) + MathPen.lineRoom(em: em).height + MathPen.ringReach + Metrics.aboveNote
    }

    /// The small letters of a reason stand level with a minus sign in its line. One of several lines is centered there when the
    /// line is tall enough for all of it, such as a matrix, and otherwise starts there.
    private static func beside(_ line: MathSetLine, _ note: Words, em: CGFloat) -> CGFloat {
        let axis = line.baselines.first - MathRenderer.axis * em
        let centered = axis - (note.middle + note.lastMiddle) / 2
        let isTall = line.baselines.first == line.baselines.last && note.size.height <= line.height
        return isTall ? centered : axis - note.middle
    }
}
