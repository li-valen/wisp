import CoreGraphics

/// Lays out what SwiftMath cannot: arrays with lines, `\middle`, and anything around them. Everything else goes to
/// SwiftMath in one piece, so its spacing stays as it was set.
struct MathComposer {
    enum Metrics {
        /// The height of the middle of a minus sign, which fences and tables center on.
        static let axis: CGFloat = 0.25
        static let rowAscent: CGFloat = 0.84
        static let rowDescent: CGFloat = 0.36
        /// Between rows that are taller than a line.
        static let rowGap: CGFloat = 0.16
        static let columnGap: CGFloat = 1
        /// Between a table and its edge or fence, when lines run up to it.
        static let edge: CGFloat = 0.22
        static let rule: CGFloat = 0.055
        static let bar: CGFloat = 0.055
        /// The font has brackets up to this height. Larger ones are put together here.
        static let tallestBracket: CGFloat = 2.65
        /// Between a large bracket and what it holds.
        static let insideTall: CGFloat = 0.12
        /// Above and below a line between rows, to the letters.
        static let aroundRule: CGFloat = 0.27
        static let capHeight: CGFloat = 0.67
        /// Angle brackets around anything taller are drawn here.
        static let tallestAngle: CGFloat = 1.1
        static let doubleRule: CGFloat = 0.16
        static let script: CGFloat = 0.7
        static let aroundMiddle: CGFloat = 0.3
        /// The space around a relation.
        static let relationGap: CGFloat = 5.0 / 18
    }

    let isDisplay: Bool
    /// Whether the formula is so tall that its brackets may be.
    var isTall = false

    func layout(_ nodes: [LaTeXNode]) throws -> MathLayout {
        guard nodes.needsComposer(isTall: isTall) else {
            let whole = try ink(latex(nodes))
            guard whole.ascent + whole.descent > Metrics.tallestBracket, nodes.needsComposer(isTall: true) else { return whole }
            return try MathComposer(isDisplay: isDisplay, isTall: true).layout(nodes)
        }
        var parts: [MathLayout] = []
        var run: [LaTeXNode] = []
        for node in nodes {
            guard node.needsComposer(isTall: isTall) else { run.append(node); continue }
            // Something empty stands in for the composed part, so that signs next to it are spaced.
            parts.append(try self.run(run, isAfter: !parts.isEmpty, isBefore: true))
            parts.append(try composed(node))
            run = []
        }
        parts.append(try self.run(run, isAfter: true, isBefore: false))
        return .row(parts)
    }

    private func latex(_ nodes: [LaTeXNode]) -> String {
        var writer = LaTeXWriter(style: isDisplay ? .display : .text)
        writer.scriptGap = #"\rule{0.07em}{0em}"#
        writer.measure = { content in
            (try? MathInk(content, isDisplay: false)).map { (Double($0.width), Double($0.ascent), Double($0.descent)) }
        }
        return writer.write(nodes)
    }

    private func run(_ nodes: [LaTeXNode], isAfter: Bool, isBefore: Bool) throws -> MathLayout {
        guard !nodes.isEmpty else { return .empty }
        return try ink((isAfter ? LaTeXWriter.nothing : "") + latex(nodes) + (isBefore ? LaTeXWriter.nothing : ""))
    }

    private func ink(_ latex: String) throws -> MathLayout {
        latex.isEmpty ? .empty : MathLayout(try MathInk(latex, isDisplay: isDisplay))
    }

    private func composed(_ node: LaTeXNode) throws -> MathLayout {
        guard node.needsComposer(isTall: isTall) else { return try layout([node]) }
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
            let middle = middles[index] == "|" ? Self.bar(ascent, descent) : try delimiter(middles[index], ascent, descent)
            row.append(MathLayout([middle.moved(x: Metrics.aroundMiddle)], width: middle.width + Metrics.aroundMiddle * 2))
        }
        return .row(row + [try delimiter(right, ascent, descent, isRight: true)])
    }

    /// One delimiter, as tall as SwiftMath makes it around something of this size.
    private func delimiter(_ name: String, _ ascent: CGFloat, _ descent: CGFloat, isRight: Bool = false) throws -> MathLayout {
        guard name != "." else { return .empty }
        if let tall = tallDelimiter(name, ascent, descent) {
            return tall.moved(x: isRight ? Metrics.insideTall : 0).widened(by: Metrics.insideTall)
        }
        if LaTeXFence.angles.contains(name) { return try angle(isLeft: name == #"\langle"# || name == "<", ascent, descent) }
        func em(_ value: CGFloat) -> String { "\((Double(value) * 1000).rounded() / 1000)em" }
        let content = "\\rule[\(em(-descent))]{0em}{\(em(ascent + descent))}"
        let spaced = name.last?.isLetter == true ? name + " " : name
        return try ink(isRight ? #"\left.\#(content)\right\#(spaced)"# : #"\left\#(spaced)\#(content)\right."#)
    }

    /// SwiftMath's own bar leaves too much space around itself to stand between two things.
    private static func bar(_ ascent: CGFloat, _ descent: CGFloat) -> MathLayout {
        let half = max(ascent - Metrics.axis, descent + Metrics.axis)
        let rect = CGRect(x: 0, y: Metrics.axis - half, width: Metrics.bar, height: half * 2)
        return MathLayout(width: Metrics.bar, ascent: rect.maxY, descent: -rect.minY, pieces: []).adding(rules: [rect])
    }

    /// Bars and brackets that are taller than any in the font, or nil. Like the others they center on the axis.
    private func tallDelimiter(_ name: String, _ ascent: CGFloat, _ descent: CGFloat) -> MathLayout? {
        let half = max(ascent - Metrics.axis, descent + Metrics.axis)
        guard half * 2 > Metrics.tallestBracket else { return nil }
        if name == "|" || name == #"\|"# {
            let bar = Self.bar(ascent, descent)
            let bars = name == "|" ? [bar] : [bar, bar.moved(x: Metrics.doubleRule)]
            return MathLayout(bars, width: Metrics.bar + (name == "|" ? 0 : Metrics.doubleRule))
        }
        return TallBracket(name)?.layout(half: half, axis: Metrics.axis)
    }

    private func angle(isLeft: Bool, _ ascent: CGFloat, _ descent: CGFloat) throws -> MathLayout {
        guard ascent + descent > Metrics.tallestAngle else { return try ink(isLeft ? #"\langle "# : #"\rangle "#) }
        let half = max(ascent - Metrics.axis, descent + Metrics.axis)
        let width = 0.16 + half * 0.16
        let (tip, ends) = isLeft ? (0.1, width + 0.1) : (width, 0)
        let points = [CGPoint(x: ends, y: Metrics.axis + half), CGPoint(x: tip, y: Metrics.axis), CGPoint(x: ends, y: Metrics.axis - half)]
        let line = MathLayout.Piece(shape: .line(points, Metrics.bar), origin: .zero, scale: 1)
        return MathLayout(width: width + 0.1, ascent: Metrics.axis + half, descent: half - Metrics.axis, pieces: [line])
    }

    // MARK: Tables

    private func table(_ table: LaTeXTable) throws -> MathLayout {
        let isAligned = ["aligned", "align", "alignat", "alignedat", "split", "gather", "gathered", "eqnarray", "multline"].contains(table.name)
        let cell = MathComposer(isDisplay: isDisplay && (isAligned || table.name == "dcases"), isTall: false)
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
        let hasRules = !table.rules.isEmpty
        let gap = hasRules ? Metrics.aroundRule : Metrics.rowGap / 2
        let least = hasRules ? (Metrics.capHeight + gap, gap) : (Metrics.rowAscent, Metrics.rowDescent)
        rows = cells.map { row in (max(least.0, (row.map(\.ascent).max() ?? 0) + gap), max(least.1, (row.map(\.descent).max() ?? 0) + gap)) }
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
