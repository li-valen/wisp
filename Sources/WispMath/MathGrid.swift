import CoreGraphics

/// Rows and columns with lines between them.
struct MathGrid {
    typealias Metrics = MathComposer.Metrics

    struct RowSize {
        let ascent: CGFloat
        let descent: CGFloat

        func union(_ other: RowSize) -> RowSize { RowSize(ascent: max(ascent, other.ascent), descent: max(descent, other.descent)) }
    }

    private let table: LaTeXTable
    private let cells: [[MathLayout]]
    private let isAligned: Bool
    private let lefts: [CGFloat]
    private let widths: [CGFloat]
    private let rows: [RowSize]
    private let width: CGFloat

    /// `least` is how tall the rows of the other matrices in the formula are, so that all of them line up.
    init(_ table: LaTeXTable, cells: [[MathLayout]], isAligned: Bool, least: [RowSize]? = nil) {
        self.table = table
        self.cells = cells
        self.isAligned = isAligned
        let count = max(table.columnCount, table.alignments.count)
        let widths = (0 ..< count).map { column in cells.compactMap { column < $0.count ? $0[column].width : nil }.max() ?? 0 }
        // A line between rows has to reach past the letters on both sides.
        let hasRules = !table.rules.isEmpty
        let start = hasRules || table.bars[0] != nil ? Metrics.edge : 0
        let gaps = (0 ..< count).map { isAligned && $0 % 2 == 0 ? Metrics.relationGap : Metrics.columnGap }
        lefts = widths.indices.map { column in start + (0 ..< column).reduce(0) { $0 + widths[$1] + gaps[$1] } }
        self.widths = widths
        width = (lefts.last ?? 0) + (widths.last ?? 0) + (hasRules || table.bars[count] != nil ? Metrics.edge : 0)
        let own = Self.rowSizes(table, cells)
        rows = own.indices.map { index in least.flatMap { $0.count == own.count ? $0[index].union(own[index]) : nil } ?? own[index] }
    }

    /// Every row is at least as tall as a line of text, whatever letters it holds. So all matrices with as many rows are just
    /// as tall, and their brackets keep clear of what is in them.
    static func rowSizes(_ table: LaTeXTable, _ cells: [[MathLayout]]) -> [RowSize] {
        let gap = table.rules.isEmpty ? Metrics.rowGap / 2 : Metrics.aroundRule
        let strut = RowSize(ascent: Metrics.rowAscent, descent: Metrics.rowDescent)
        return cells.map { row in
            strut.union(RowSize(ascent: (row.map(\.ascent).max() ?? 0) + gap, descent: (row.map(\.descent).max() ?? 0) + gap))
        }
    }

    func layout() -> MathLayout {
        let height = rows.reduce(0) { $0 + $1.ascent + $1.descent }
        let top = Metrics.axis + height / 2
        // The top edge of each row, and the bottom of the last one.
        let edges = rows.reduce(into: [top]) { $0.append($0[$0.count - 1] - $1.ascent - $1.descent) }
        let placed = cells.enumerated().flatMap { index, row in
            row.enumerated().map { column, cell in cell.moved(x: x(of: cell, in: column), y: edges[index] - rows[index].ascent) }
        }
        let content = MathLayout(placed, width: width)
        // Lines of a derivation are not in a box, so they are as tall as their ink.
        guard !isAligned || !table.bars.isEmpty || !table.rules.isEmpty else { return content }
        let whole = MathLayout(width: width, ascent: top, descent: height - top, pieces: content.pieces)
        return whole.adding(rules: bars(top: top, bottom: top - height) + table.rules.map { index in
            CGRect(x: 0, y: edges[min(index, rows.count)] - Metrics.rule / 2, width: width, height: Metrics.rule)
        })
    }

    private func x(of cell: MathLayout, in column: Int) -> CGFloat {
        let free = widths[column] - cell.width
        switch alignment(of: column) {
        case .left: return lefts[column]
        case .center: return lefts[column] + free / 2
        case .right: return lefts[column] + free
        }
    }

    private func alignment(of column: Int) -> LaTeXTable.Alignment {
        if column < table.alignments.count { return table.alignments[column] }
        if ["cases", "dcases", "rcases"].contains(table.name) { return .left }
        return isAligned && table.columnCount > 1 ? (column % 2 == 0 ? .right : .left) : .center
    }

    /// Lines between columns end a little before the brackets do, but meet a line at the very top or bottom.
    private func bars(top: CGFloat, bottom: CGFloat) -> [CGRect] {
        let high = top - (table.rules.contains(0) ? 0 : Metrics.barInset)
        let low = bottom + (table.rules.contains(rows.count) ? 0 : Metrics.barInset)
        return table.bars.flatMap { column, count -> [CGRect] in
            let middle = column == 0 ? 0 : column < lefts.count ? lefts[column] - Metrics.columnGap / 2 : width
            return (0 ..< min(count, 2)).map { index in
                let x = middle + (CGFloat(index) - CGFloat(min(count, 2) - 1) / 2) * Metrics.doubleRule
                return CGRect(x: x - Metrics.rule / 2, y: low, width: Metrics.rule, height: high - low)
            }
        }
    }
}

/// What the matrices of one formula share. Two next to each other have rows of the same height, so their brackets match and
/// their entries stand on the same lines.
struct MathMatrices {
    static let none = MathMatrices(cells: [:], rows: [:])

    /// The entries of every matrix, already typeset.
    let cells: [LaTeXTable: [[MathLayout]]]
    /// The rows of the largest, by how many there are.
    let rows: [Int: [MathGrid.RowSize]]

    private init(cells: [LaTeXTable: [[MathLayout]]], rows: [Int: [MathGrid.RowSize]]) { (self.cells, self.rows) = (cells, rows) }

    init(in nodes: [LaTeXNode], cell: MathComposer) throws {
        let tables = Set(Self.matrices(in: nodes))
        cells = try tables.reduce(into: [:]) { cells, table in cells[table] = try table.rows.map { try $0.map { try cell.layout($0) } } }
        rows = cells.reduce(into: [:]) { rows, item in
            let sizes = MathGrid.rowSizes(item.key, item.value)
            rows[sizes.count] = rows[sizes.count].map { zip($0, sizes).map { $0.union($1) } } ?? sizes
        }
    }

    private static let names = MathVocabulary.matrices.subtracting(["smallmatrix"]).union(["array"])

    /// Those that stand in the line itself, and not inside another one or in a fraction.
    private static func matrices(in nodes: [LaTeXNode]) -> [LaTeXTable] {
        nodes.flatMap { node -> [LaTeXTable] in
            switch node {
            case let .table(table): return names.contains(table.name) ? [table] : []
            case let .fence(fence): return fence.parts.flatMap(matrices)
            case let .group(nodes): return matrices(in: nodes)
            case let .scripts(base?, _, _): return matrices(in: [base])
            case .symbol, .command, .text, .mark, .scripts: return []
            }
        }
    }
}
