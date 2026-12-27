import CoreGraphics
import WispMath

/// Lines of math as ink: clean type, with a drawn margin beside it and the coral of the voice around one line.
extension LaidOutMathBoard: InkSource {
    private static let marginWeight: CGFloat = 1.3
    private static let noteInset: CGFloat = 4
    /// The margin line keeps away from a line that is too long for the column.
    private static let besideMargin: CGFloat = 8

    /// From the ink of a line to the ring around it.
    private static func ringRoom(em: CGFloat) -> CGSize { CGSize(width: max(10, em * 0.38), height: max(6, em * 0.26)) }

    func elements(_ theme: CanvasTheme) -> [InkElement] {
        let marks = focused.map { row in
            MathPen(scale: 1).highlight(row.id, around: row.ink, frame: row.math, room: Self.ringRoom(em: em), host: .node(row.id), theme: theme)
        }
        let lines = rows.flatMap { row in [line(row, theme), note(row, theme)].compactMap { $0 } }
        return [marginLine(theme), marks?.wash].compactMap { $0 } + lines + [marks?.ring].compactMap { $0 }
    }

    private func line(_ row: Row, _ theme: CanvasTheme) -> InkElement? {
        guard !row.math.isNull else { return nil }
        let formulas = row.formulas.map { InkElement.Part.formula(LabelText($0.layout, em: $0.em), in: $0.frame, scale: 1, theme.ink) }
        let words = row.words.map { InkElement.Part.text($0.text, at: $0.corner, scale: $0.scale, theme.softInk) }
        return InkElement(key: .node(row.id), frame: row.math, parts: formulas + (words.map { [$0] } ?? []))
    }

    /// Reasons are in the serif of a margin note, in the green of the theme.
    private func note(_ row: Row, _ theme: CanvasTheme) -> InkElement? {
        row.note.map { InkElement(key: .tick(row.id), frame: $0.frame, parts: [.text($0.text, at: $0.corner, scale: $0.scale, theme.sage.ink)]) }
    }

    /// The line beside the reasons, with a gap where a long line of math runs across.
    private func marginLine(_ theme: CanvasTheme) -> InkElement? {
        guard let margin, let first = rows.first, let last = rows.last else { return nil }
        let runs = rows.reduce(into: [[Row]]()) { runs, row in
            if row.math.maxX > margin - Self.besideMargin { return runs.append([]) }
            if runs.isEmpty { runs.append([]) }
            runs[runs.count - 1].append(row)
        }.filter { !$0.isEmpty }
        let strokes = runs.enumerated().map { index, run in
            let ends = [run[0].frame.minY + Self.noteInset, run[run.count - 1].frame.maxY - Self.noteInset].map { CGPoint(x: margin, y: $0) }
            return MathPen(scale: 1).stroke(ends, weight: Self.marginWeight, wobble: 1.2, entry: 0.5, exit: 0.4, seed: "margin\(index)")
        }
        return InkElement(
            key: .axis, frame: CGRect(x: margin, y: first.frame.minY, width: 0, height: last.frame.maxY - first.frame.minY), isLine: true,
            parts: strokes.map { .pen($0, theme.paper.mixed(with: theme.sage.ink, by: 0.55)) }
        )
    }

    /// What VoiceOver says for the lines.
    var spokenSummary: String {
        let spoken = board.lines.map { MathRenderer.readable($0.latex) + ($0.note.isEmpty ? "" : ", " + MathText.spoken($0.note)) }
        return ([MathText.spoken(board.title)] + spoken).filter { !$0.isEmpty }.joined(separator: ". ")
    }
}
