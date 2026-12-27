import CoreGraphics
import WispMath

/// One way to set a board.
struct MathAttempt {
    let em: CGFloat
    var breaksLines = false
    /// The left sides of long lines stand above the rest, which makes a board much narrower.
    var hangsLines = false
    /// Lines that are too wide are set smaller than the others.
    var shrinksLines = false

    /// The size of the reasons, where 1 is that of any note. In few steps, so that text is measured once.
    var noteScale: CGFloat { em >= 28 ? 1.2 : em >= 22 ? 1.1 : em >= 16 ? 1 : em >= 9 ? 0.8 : em * 0.08 }
}

struct MathBoardLine {
    let line: MathBoard.Line
    let formula: MathFormula

    init(_ line: MathBoard.Line, arrowWidth: CGFloat = 0) {
        self.line = line
        formula = MathRenderer.formula(line.latex, arrowWidth: arrowWidth)
    }

    var leadWidth: CGFloat { formula.tail.isEmpty || formula.lead.width == 0 ? 0 : formula.lead.width + MathRenderer.relationGap }

    /// How far it reaches when nothing is broken and its relation is at `anchor`.
    func naturalWidth(em: CGFloat, anchor: CGFloat) -> CGFloat {
        formula.tail.isEmpty ? formula.lead.width * em : anchor + (formula.whole.width - leadWidth) * em
    }
}

/// Sets one line into the width it has, with its main relation at `anchor`.
struct MathLineSetter {
    private typealias Part = (layout: MathLayout, x: CGFloat, line: Int)

    private static let betweenParts: CGFloat = 0.4
    /// How far the rest of a line is set in when its left side stands above it, in em.
    static let hangingIndent: CGFloat = 1.1

    let width: CGFloat
    let anchor: CGFloat
    let attempt: MathAttempt

    /// Nil when the line does not fit in this way.
    func set(_ line: MathBoardLine) -> MathSetLine? {
        let formula = line.formula
        if formula.isPlain { return plain(line) }
        guard !formula.tail.isEmpty else { return single(formula.lead) }
        if attempt.hangsLines, line.leadWidth > 0 { return hanging(line) }
        let (gap, edge) = (MathRenderer.relationGap, MathRenderer.displayWeight)
        let widest = (formula.tail.map(\.width).max() ?? 0) + edge
        let whole = formula.tail.reduce(-gap) { $0 + $1.width + gap } + edge
        let needed = attempt.breaksLines ? widest : whole
        let fit = min(1, (width - anchor) / (needed * attempt.em), line.leadWidth > 0 ? anchor / (line.leadWidth * attempt.em) : 1)
        guard fit >= 0.999 || attempt.shrinksLines else { return nil }
        let em = attempt.em * min(1, fit)
        let lead: [Part] = formula.lead.width > 0 ? [(formula.lead, -gap - formula.lead.width, 0)] : []
        return stacked(lead + broken(formula.tail, room: (width - anchor) / em), em: em, left: anchor, relation: anchor)
    }

    private func single(_ layout: MathLayout) -> MathSetLine? {
        let natural = (layout.width + MathRenderer.displayWeight) * attempt.em
        guard natural <= width || attempt.shrinksLines else { return nil }
        return stacked([(layout, 0, 0)], em: attempt.em * min(1, width / natural), left: 0, relation: nil)
    }

    /// The left side on its own line, unless there is room for all of it, and everything else below.
    private func hanging(_ line: MathBoardLine) -> MathSetLine? {
        let (formula, em) = (line.formula, attempt.em)
        guard (formula.whole.width + MathRenderer.displayWeight) * em > width else { return single(formula.whole) }
        let widest = max(formula.lead.width * em, anchor + (formula.tail.map(\.width).max() ?? 0) * em) + MathRenderer.displayWeight * em
        guard widest <= width else { return nil }
        let rest = broken(formula.tail, room: (width - anchor) / em).map { ($0.layout, $0.x, $0.line + 1) }
        return stacked([(formula.lead, -anchor / em, 0)] + rest, em: em, left: anchor, relation: anchor)
    }

    /// The parts of a formula with their x from the relation and the number of their line, all in em.
    private func broken(_ tail: [MathLayout], room: CGFloat) -> [Part] {
        var (parts, x, line): ([Part], CGFloat, Int) = ([], 0, 0)
        for part in tail {
            if x > 0, x + part.width + MathRenderer.displayWeight > room + 0.001 { (x, line) = (0, line + 1) }
            parts.append((part, x, line))
            x += part.width + MathRenderer.relationGap
        }
        return parts
    }

    private func stacked(_ parts: [Part], em: CGFloat, left: CGFloat, relation: CGFloat?) -> MathSetLine {
        let edge = MathRenderer.displayWeight / 2 * em
        var (formulas, baselines, y): ([LaidOutMathBoard.Formula], [CGFloat], CGFloat) = ([], [], 0)
        for line in 0 ... (parts.map(\.line).max() ?? 0) {
            let row = parts.filter { $0.line == line }
            if line > 0 { y += Self.betweenParts * em }
            let baseline = y + (row.map(\.layout.ascent).max() ?? 0) * em + edge
            formulas += row.map { part in
                .init(layout: part.layout, origin: CGPoint(x: left + part.x * em + (relation == nil ? edge : 0), y: baseline), em: em)
            }
            baselines.append(baseline)
            y = baseline + (row.map(\.layout.descent).max() ?? 0) * em + edge
        }
        return MathSetLine(formulas: formulas, relation: relation, height: y, baselines: (baselines[0], baselines[baselines.count - 1]))
    }

    /// LaTeX that cannot be read is set as words, which wrap.
    private func plain(_ line: MathBoardLine) -> MathSetLine {
        let text = LabelText(unreadable: line.line.latex, em: attempt.em, width: width)
        let last = text.size.height - text.rowHeight
        let baseline = text.middle + MathRenderer.axis * attempt.em
        return MathSetLine(
            words: .init(text: text, corner: .zero, scale: 1), height: text.size.height, baselines: (baseline, baseline + max(0, last))
        )
    }
}
