import CoreGraphics

/// Lays out what SwiftMath cannot: arrays with lines, `\middle`, and anything around them. Everything else goes to
/// SwiftMath in one piece, so its spacing stays as it was set.
struct MathComposer {
    enum Metrics {
        /// The height of the middle of a minus sign, which fences and tables center on.
        static let axis: CGFloat = 0.28
        static let rowAscent: CGFloat = 0.84
        static let rowDescent: CGFloat = 0.36
        /// Between rows that are taller than a line.
        static let rowGap: CGFloat = 0.16
        static let columnGap: CGFloat = 1
        /// Between a table and its edge or fence, when lines run up to it.
        static let edge: CGFloat = 0.22
        static let rule: CGFloat = 0.075
        static let doubleRule: CGFloat = 0.16
        static let script: CGFloat = 0.7
        static let aroundMiddle: CGFloat = 0.24
        /// The space around a relation.
        static let relationGap: CGFloat = 5.0 / 18
    }

    let isDisplay: Bool

    func layout(_ nodes: [LaTeXNode]) throws -> MathLayout {
        guard nodes.needsComposer else { return try ink(Self.latex(nodes)) }
        var parts: [MathLayout] = []
        var run: [LaTeXNode] = []
        for node in nodes {
            guard node.needsComposer else { run.append(node); continue }
            // Something empty stands in for the composed part, so that signs next to it are spaced.
            parts.append(try self.run(run, isAfter: !parts.isEmpty, isBefore: true))
            parts.append(try composed(node))
            run = []
        }
        parts.append(try self.run(run, isAfter: true, isBefore: false))
        return .row(parts)
    }

    static func latex(_ nodes: [LaTeXNode]) -> String {
        LaTeXWriter { content in
            (try? MathInk(content, isDisplay: false)).map { (Double($0.width), Double($0.ascent), Double($0.descent)) }
        }.write(nodes)
    }

    private func run(_ nodes: [LaTeXNode], isAfter: Bool, isBefore: Bool) throws -> MathLayout {
        guard !nodes.isEmpty else { return .empty }
        return try ink((isAfter ? LaTeXWriter.nothing : "") + Self.latex(nodes) + (isBefore ? LaTeXWriter.nothing : ""))
    }

    private func ink(_ latex: String) throws -> MathLayout {
        latex.isEmpty ? .empty : MathLayout(try MathInk(latex, isDisplay: isDisplay))
    }

    private func composed(_ node: LaTeXNode) throws -> MathLayout {
        switch node {
        case let .group(nodes): return try layout(nodes)
        case let .table(table): return try self.table(table)
        case let .fence(fence): return try self.fence(fence)
        case let .scripts(base?, sub, sup): return try scripts(on: composed(base), sub: sub, sup: sup)
        case .symbol, .command, .text, .mark, .scripts: return try layout([node])
        }
    }

    // MARK: Scripts

    private func scripts(on base: MathLayout, sub: [LaTeXNode]?, sup: [LaTeXNode]?) throws -> MathLayout {
        let small = MathComposer(isDisplay: false)
        let x = base.width + 0.05
        let below = try sub.map { try small.layout($0).scaled(by: Metrics.script) }.map { $0.moved(x: x, y: -base.descent - $0.ascent * 0.35) }
        let above = try sup.map { try small.layout($0).scaled(by: Metrics.script) }.map { $0.moved(x: x, y: base.ascent - $0.ascent * 0.65) }
        let all = [base, below, above].compactMap { $0 }
        return MathLayout(all, width: x + (max(below?.width ?? 0, above?.width ?? 0)) + 0.05)
    }

    // MARK: Fences

    private func fence(_ fence: LaTeXFence) throws -> MathLayout {
        let parts = try fence.parts.map { try layout($0) }
        return try fenced(parts, fence.left, fence.middles, fence.right)
    }

    private func fenced(_ parts: [MathLayout], _ left: String, _ middles: [String], _ right: String) throws -> MathLayout {
        let height = MathLayout(parts, width: 0)
        // At least as tall as a letter, so that a fence around nothing can be seen.
        let (ascent, descent) = (max(height.ascent, 0.72), max(height.descent, 0.02))
        var row = [try delimiter(left, ascent, descent)]
        for (index, part) in parts.enumerated() {
            row.append(part)
            guard index < middles.count else { continue }
            let middle = try delimiter(middles[index], ascent, descent)
            row.append(MathLayout([middle.moved(x: Metrics.aroundMiddle)], width: middle.width + Metrics.aroundMiddle * 2))
        }
        return .row(row + [try delimiter(right, ascent, descent, isRight: true)])
    }

    /// One delimiter, as tall as SwiftMath makes it around something of this size.
    private func delimiter(_ name: String, _ ascent: CGFloat, _ descent: CGFloat, isRight: Bool = false) throws -> MathLayout {
        guard name != "." else { return .empty }
        func em(_ value: CGFloat) -> String { "\((Double(value) * 1000).rounded() / 1000)em" }
        let content = "\\rule[\(em(-descent))]{0em}{\(em(ascent + descent))}"
        let spaced = name.last?.isLetter == true ? name + " " : name
        return try ink(isRight ? #"\left.\#(content)\right\#(spaced)"# : #"\left\#(spaced)\#(content)\right."#)
    }

    // MARK: Tables

    private func table(_ table: LaTeXTable) throws -> MathLayout {
        let isAligned = ["aligned", "align", "alignat", "alignedat", "split", "gather", "gathered", "eqnarray", "multline"].contains(table.name)
        let cell = MathComposer(isDisplay: isDisplay && (isAligned || table.name == "dcases"))
        let grid = MathGrid(table, cells: try table.rows.map { try $0.map { try cell.layout($0) } }, isAligned: isAligned)
        let content = grid.layout()
        switch table.name {
        case "pmatrix": return try fenced([content], "(", [], ")")
        case "bmatrix": return try fenced([content], "[", [], "]")
        case "Bmatrix": return try fenced([content], #"\{"#, [], #"\}"#)
        case "vmatrix": return try fenced([content], "|", [], "|")
        case "Vmatrix": return try fenced([content], #"\|"#, [], #"\|"#)
        case "cases", "dcases": return try fenced([content], #"\{"#, [], ".")
        case "rcases": return try fenced([content], ".", [], #"\}"#)
        case "smallmatrix", "substack": return content.scaled(by: Metrics.script)
        default: return content
        }
    }
}

/// Rows and columns with lines between them.
private struct MathGrid {
    typealias Metrics = MathComposer.Metrics

    private let table: LaTeXTable
    private let cells: [[MathLayout]]
    private let isAligned: Bool
    private let lefts: [CGFloat]
    private let widths: [CGFloat]
    private let rows: [(ascent: CGFloat, descent: CGFloat)]
    private let width: CGFloat

    init(_ table: LaTeXTable, cells: [[MathLayout]], isAligned: Bool) {
        self.table = table
        self.cells = cells
        self.isAligned = isAligned
        let count = max(table.columnCount, table.alignments.count)
        let widths = (0..<count).map { column in cells.compactMap { column < $0.count ? $0[column].width : nil }.max() ?? 0 }
        let start = table.bars[0] == nil ? 0 : Metrics.edge
        let gaps = (0..<count).map { isAligned && $0 % 2 == 0 ? Metrics.relationGap : Metrics.columnGap }
        lefts = widths.indices.map { column in start + (0..<column).reduce(0) { $0 + widths[$1] + gaps[$1] } }
        self.widths = widths
        width = (lefts.last ?? 0) + (widths.last ?? 0) + (table.bars[count] == nil ? 0 : Metrics.edge)
        rows = cells.map { row in
            (max(Metrics.rowAscent, (row.map(\.ascent).max() ?? 0) + Metrics.rowGap / 2), max(Metrics.rowDescent, (row.map(\.descent).max() ?? 0) + Metrics.rowGap / 2))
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
        let hasLines = !table.bars.isEmpty || !table.rules.isEmpty
        let content = MathLayout(placed, width: width)
        guard hasLines else { return content }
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

    private func bars(top: CGFloat, bottom: CGFloat) -> [CGRect] {
        table.bars.flatMap { column, count -> [CGRect] in
            let middle = column == 0 ? 0 : column < lefts.count ? lefts[column] - Metrics.columnGap / 2 : width
            return (0..<min(count, 2)).map { index in
                let x = middle + (CGFloat(index) - CGFloat(min(count, 2) - 1) / 2) * Metrics.doubleRule
                return CGRect(x: x - Metrics.rule / 2, y: bottom, width: Metrics.rule, height: top - bottom)
            }
        }
    }
}
