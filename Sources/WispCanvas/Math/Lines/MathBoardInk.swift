import CoreGraphics
import WispMath

/// Lines of math as ink: clean type, with a drawn margin beside it and the coral of the voice around one line.
extension LaidOutMathBoard: InkSource {
    private static let marginWeight: CGFloat = 1.3
    private static let noteInset: CGFloat = 4

    func elements(_ theme: CanvasTheme) -> [InkElement] {
        let marks = focused.map { row in
            MathPen(scale: 1).highlight(row.id, around: row.math, host: .node(row.id), theme: theme)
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

    private func marginLine(_ theme: CanvasTheme) -> InkElement? {
        guard let margin, let first = rows.first, let last = rows.last else { return nil }
        let (top, bottom) = (CGPoint(x: margin, y: first.frame.minY + Self.noteInset), CGPoint(x: margin, y: last.frame.maxY - Self.noteInset))
        let stroke = MathPen(scale: 1).stroke([top, bottom], weight: Self.marginWeight, wobble: 1.2, entry: 0.5, exit: 0.4, seed: "margin")
        return InkElement(
            key: .axis, frame: CGRect(origin: top, size: CGSize(width: 0, height: bottom.y - top.y)), isLine: true,
            parts: [.pen(stroke, theme.paper.mixed(with: theme.sage.ink, by: 0.55))]
        )
    }

    /// What VoiceOver says for the lines.
    var spokenSummary: String {
        let spoken = board.lines.map { MathRenderer.readable($0.latex) + ($0.note.isEmpty ? "" : ", " + MathText.spoken($0.note)) }
        return ([MathText.spoken(board.title)] + spoken).filter { !$0.isEmpty }.joined(separator: ". ")
    }
}
