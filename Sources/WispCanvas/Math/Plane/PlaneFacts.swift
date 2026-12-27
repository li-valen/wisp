import CoreGraphics
import WispMath

/// The numbers next to a plane, typeset. Their equals signs stand in one column, as on a board of math.
struct PlaneFacts {
    private enum Metrics {
        static let matrixSize: CGFloat = 23
        static let size: CGFloat = 20
        static let noteWidth: CGFloat = 190
        /// The room at which everything is at its natural size.
        static let usualWidth: CGFloat = 160
        /// How much larger everything may get where there is room.
        static let largest: CGFloat = 1.25
        /// Between two lines, in points at scale 1. The ring around the one that the voice is at fits in.
        static let gap: CGFloat = 23
        /// Between the matrix and the numbers when they stand below the plane.
        static let columns: CGFloat = 40
    }

    /// One line before it has a place, with x counted from its equals sign.
    private struct Row {
        let id: String
        let layers: [LaidOutPlane.Fact.Layer]
        let left: CGFloat
        let size: CGSize

        func placed(at corner: CGPoint) -> LaidOutPlane.Fact {
            LaidOutPlane.Fact(id: id, layers: layers, frame: CGRect(origin: .zero, size: size)).moved(by: corner)
        }
    }

    let matrix: Matrix2
    let facts: MatrixFacts

    func placed(in room: CGRect, isBeside: Bool) -> [LaidOutPlane.Fact] {
        guard room.width > 1, room.height > 1 else { return [] }
        let natural = isBeside ? column(scale: 1, width: room.width) : band(scale: 1)
        let fit = min(room.height / natural.size.height, isBeside ? room.width / Metrics.usualWidth : room.width / natural.size.width, Metrics.largest)
        let block = isBeside ? column(scale: fit, width: room.width) : band(scale: fit)
        // In the middle of what is left beside the plane, or to the left under it.
        let corner = CGPoint(
            x: room.minX + (isBeside ? max(room.width - block.size.width, 0) / 2 : 0), y: room.minY + (isBeside ? (room.height - block.size.height) / 2 : 0)
        )
        return block.lines.map { $0.moved(by: corner) }
    }

    /// All lines under each other. One that is too wide is set smaller, and the others keep their size.
    private func column(scale: CGFloat, width: CGFloat) -> (lines: [LaidOutPlane.Fact], size: CGSize) {
        let rows = ([matrixRow] + numberRows).map { row in
            let natural = row(scale)
            return natural.size.width > width ? row(scale * width / natural.size.width) : natural
        }
        return Self.stacked(rows + [noteRow(width: width)].compactMap { $0 }, gap: Metrics.gap * scale, width: width)
    }

    /// The matrix, and everything else to its right.
    private func band(scale: CGFloat) -> (lines: [LaidOutPlane.Fact], size: CGSize) {
        let rest = Self.stacked(numbers(scale) + [noteRow(width: Metrics.noteWidth)].compactMap { $0 }, gap: Metrics.gap * scale * 0.4)
        let first = Self.stacked([matrixRow(scale)], gap: 0)
        let left = first.size.width + Metrics.columns * scale
        let height = max(first.size.height, rest.size.height)
        let lines = first.lines.map { $0.moved(by: CGPoint(x: 0, y: (height - first.size.height) / 2)) } + rest.lines.map { $0.moved(by: CGPoint(x: left, y: 0)) }
        return (lines, CGSize(width: left + rest.size.width, height: height))
    }

    /// From the top down, with the equals signs under each other, except for a row that would then be too wide.
    private static func stacked(_ rows: [Row], gap: CGFloat, width: CGFloat = .infinity) -> (lines: [LaidOutPlane.Fact], size: CGSize) {
        let anchor = rows.map(\.left).max() ?? 0
        let tops = rows.reduce(into: [CGFloat(0)]) { $0.append($0[$0.count - 1] + $1.size.height + gap) }
        let lines = zip(rows, tops).map { row, top in row.placed(at: CGPoint(x: row.left > 0 ? max(0, min(anchor - row.left, width - row.size.width)) : 0, y: top)) }
        return (lines, CGSize(width: lines.map(\.frame.maxX).max() ?? 0, height: max(tops[rows.count] - gap, 0)))
    }

    // MARK: Lines

    private func numbers(_ scale: CGFloat) -> [Row] { numberRows.map { $0(scale) } }

    private var numberRows: [(CGFloat) -> Row] {
        [
            (PlaneLayout.FactID.determinant, #"\det A "#, facts.determinant), (PlaneLayout.FactID.trace, #"\tr A "#, facts.trace),
            (PlaneLayout.FactID.eigenvalues, #"\lambda "#, facts.eigenvalues),
        ].map { id, name, value in
            { scale in
                let formula = MathRenderer.formula(name + value.claim)
                let text = LabelText(formula.whole, em: Metrics.size * scale)
                return Row(id: id, layers: [.init(text: text, corner: .zero, tint: .ink)], left: Self.left(of: formula, Metrics.size * scale), size: text.size)
            }
        }
    }

    private func noteRow(width: CGFloat) -> Row? {
        facts.note.map { note in
            let text = LabelText(note, type: .node(.note), width: width, isCentered: false)
            return Row(id: PlaneLayout.FactID.note, layers: [.init(text: text, corner: .zero, tint: .note)], left: 0, size: text.size)
        }
    }

    /// How far the equals sign is from the left.
    private static func left(of formula: MathFormula, _ em: CGFloat) -> CGFloat { ((formula.relation ?? 0) + MathRenderer.displayWeight / 2) * em }

    /// The matrix, with each column in the ink of the arrow that it is the image of. The formula is set with gaps in place of
    /// its entries, and each column is laid into them.
    private func matrixRow(_ scale: CGFloat) -> Row {
        let em = Metrics.matrixSize * scale
        func gap(_ entry: PlaneNumber) -> String { #"\phantom{\#(entry.row)}"# }
        func grid(_ a: String, _ b: String, _ c: String, _ d: String, _ name: String) -> String {
            #"\begin{\#(name)} \#(a) & \#(b) \\ \#(c) & \#(d) \end{\#(name)}"#
        }
        let (a, b, c, d) = (matrix.a, matrix.b, matrix.c, matrix.d)
        let brackets = grid(gap(a), gap(b), gap(c), gap(d), "pmatrix")
        let whole = MathRenderer.formula("A \(matrix.entries.contains(where: \.isShortened) ? #"\approx"# : "=") " + brackets)
        let columns = [(grid(a.row, gap(b), c.row, gap(d), "matrix"), LaidOutPlane.Tint.first), (grid(gap(a), b.row, gap(c), d.row, "matrix"), .second)]
        let text = LabelText(whole.whole, em: em)
        let bracketed = MathRenderer.formula(brackets).whole.width
        let layers = columns.map { latex, tint in
            let entries = MathRenderer.formula(latex).whole
            let corner = CGPoint(x: (whole.whole.width - (bracketed + entries.width) / 2) * em, y: (whole.whole.ascent - entries.ascent) * em)
            return LaidOutPlane.Fact.Layer(text: LabelText(entries, em: em), corner: corner, tint: tint)
        }
        return Row(
            id: PlaneLayout.FactID.matrix, layers: [.init(text: text, corner: .zero, tint: .ink)] + layers, left: Self.left(of: whole, em), size: text.size
        )
    }
}
