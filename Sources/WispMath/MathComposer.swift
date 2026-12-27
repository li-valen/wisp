import CoreGraphics

/// Lays out what SwiftMath cannot, or not well enough for a board: tables, large brackets, `\middle`, arrows with labels, a few
/// signs, and anything around them. Everything else goes to SwiftMath in one piece, so its spacing stays as it was set.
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
        static let edge: CGFloat = 0.26
        static let rule: CGFloat = 0.05
        static let barInset: CGFloat = 0.07
        /// SwiftMath's brackets are good up to this height.
        static let tallestBracket: CGFloat = 2.65
        /// Above and below a line between rows, to the letters.
        static let aroundRule: CGFloat = 0.27
        static let doubleRule: CGFloat = 0.16
        static let script: CGFloat = 0.7
        static let aroundMiddle: CGFloat = 0.3
        /// The space around a relation, and next to a pair of brackets.
        static let relationGap: CGFloat = 5.0 / 18
        static let thinGap: CGFloat = 3.0 / 18
        /// At least as tall as a letter, so that a fence around nothing can be seen.
        static let lowestFence = MathGrid.RowSize(ascent: 0.72, descent: 0.02)
    }

    /// How a composed part is spaced from its neighbors.
    private enum Spacing {
        case ordinary, inner, relation

        /// Something empty that SwiftMath spaces in the same way.
        var standIn: String {
            switch self {
            case .ordinary: return LaTeXWriter.nothing
            case .inner: return #"\mathinner{\#(LaTeXWriter.nothing)}"#
            case .relation: return #"\mathrel{\#(LaTeXWriter.nothing)}"#
            }
        }
    }

    let isDisplay: Bool
    /// Whether the formula is so tall that its brackets may be.
    var isTall = false
    var matrices = MathMatrices.none
    /// The least length of an arrow that a line starts with, so that such lines go on at the same place.
    var arrowWidth: CGFloat = 0

    func layout(_ nodes: [LaTeXNode]) throws -> MathLayout {
        guard nodes.needsComposer(isTall: isTall) else {
            let whole = try ink(latex(nodes))
            guard whole.ascent + whole.descent > Metrics.tallestBracket, nodes.needsComposer(isTall: true) else { return whole }
            return try MathComposer(isDisplay: isDisplay, isTall: true, matrices: matrices, arrowWidth: arrowWidth).layout(nodes)
        }
        var (parts, run): ([MathLayout], [LaTeXNode]) = ([], [])
        var before: Spacing?
        for (index, node) in nodes.enumerated() {
            guard node.needsComposer(isTall: isTall) else { run.append(node); continue }
            let spacing = spacing(of: node)
            parts.append(try self.run(run, after: before, before: spacing))
            parts.append(try composed(node, isFirst: index == 0))
            (run, before) = ([], spacing)
        }
        parts.append(try self.run(run, after: before, before: nil))
        return .row(parts)
    }

    private func latex(_ nodes: [LaTeXNode]) -> String {
        var writer = LaTeXWriter(style: isDisplay ? .display : .text)
        writer.scriptGap = #"\rule{0.07em}{0em}"#
        writer.measure = { content in
            (try? MathInk.set(content, isDisplay: false)).map { (Double($0.width), Double($0.ascent), Double($0.descent)) }
        }
        return writer.write(nodes)
    }

    /// What SwiftMath sets between two composed parts, or the bare space when there is nothing between them.
    private func run(_ nodes: [LaTeXNode], after: Spacing?, before: Spacing?) throws -> MathLayout {
        guard !nodes.isEmpty else {
            guard let after, let before else { return .empty }
            let gap = after == .relation || before == .relation ? Metrics.relationGap : after == .inner && before == .inner ? Metrics.thinGap : 0
            return MathLayout(width: gap, ascent: 0, descent: 0, pieces: [])
        }
        // A comma stays close to the bracket before it.
        let isPunctuation = [.symbol(","), .symbol("."), .symbol(";")].contains(nodes[0])
        let start = after.map { isPunctuation ? Spacing.ordinary : $0 }?.standIn ?? ""
        return try ink(start + latex(nodes) + (before?.standIn ?? ""))
    }

    private func ink(_ latex: String) throws -> MathLayout {
        latex.isEmpty ? .empty : MathLayout(try MathInk.set(latex, isDisplay: isDisplay))
    }

    private func spacing(of node: LaTeXNode) -> Spacing {
        switch node {
        case .table, .fence: return .inner
        case .symbol: return .relation
        case let .command(name, _, _): return MathSigns.isArrow(name) ? .relation : .ordinary
        case let .scripts(base?, _, _): return spacing(of: base) == .inner ? .inner : .ordinary
        case .group, .text, .mark, .scripts: return .ordinary
        }
    }

    private func composed(_ node: LaTeXNode, isFirst: Bool = false) throws -> MathLayout {
        guard node.needsComposer(isTall: isTall) else { return try layout([node]) }
        switch node {
        case let .group(nodes): return try layout(nodes)
        case let .table(table): return try self.table(table)
        case let .fence(fence): return try fenced(try fence.parts.map { try layout($0) }, fence.left, fence.middles, fence.right)
        case let .scripts(base, sub, sup): return try scripts(on: base, sub: sub, sup: sup)
        case let .symbol(symbol):
            guard let sign = MathSigns.struckTriangle(symbol).flatMap({ MathSigns.struckTriangle($0) }) else { break }
            return sign
        case let .command(name, option, arguments):
            guard let sign = try sign(name, option, arguments, least: isFirst ? arrowWidth : 0) else { break }
            return sign
        case .text, .mark: break
        }
        return try ink(latex([node]))
    }

    private func sign(_ name: String, _ option: [LaTeXNode]?, _ arguments: [[LaTeXNode]], least: CGFloat) throws -> MathLayout? {
        guard MathSigns.isArrow(name) else { return MathSigns.calligraphic(arguments[0]) }
        let labels = try Self.labels(option, arguments)
        return MathSigns.arrow(name, above: labels.above, below: labels.below, width: least, axis: Metrics.axis)
    }

    /// The labels of an arrow, set as in a line of text and then made small, which keeps the space around a minus sign.
    private static func labels(_ option: [LaTeXNode]?, _ arguments: [[LaTeXNode]]) throws -> (above: MathLayout, below: MathLayout?) {
        let small = MathComposer(isDisplay: false)
        return (try small.layout(arguments[0]).scaled(by: Metrics.script), try option.map { try small.layout($0).scaled(by: Metrics.script) })
    }

    /// The length of the arrow with labels that these nodes start with, or nil when they start with something else.
    static func leadingArrow(of nodes: [LaTeXNode]) throws -> CGFloat? {
        guard case let .command(name, option, arguments)? = nodes.first, MathSigns.isArrow(name) else { return nil }
        let labels = try labels(option, arguments)
        return MathSigns.arrowWidth(name, [labels.above, labels.below].compactMap { $0 })
    }

    // MARK: Scripts

    /// Where TeX puts them, in em.
    private enum Script {
        static let up: CGFloat = 0.45
        static let down: CGFloat = 0.21
        static let drop = (up: CGFloat(0.23), down: CGFloat(0.1))
        static let gap: CGFloat = 0.17
        static let space: CGFloat = 0.05
        /// A base that is taller than a letter carries its scripts at its corners.
        static let tallestLetter: CGFloat = 0.85
    }

    private func scripts(on base: LaTeXNode?, sub: [LaTeXNode]?, sup: [LaTeXNode]?) throws -> MathLayout {
        let base = try base.map { try composed($0) } ?? .empty
        let small = MathComposer(isDisplay: false)
        let above = try sup.map { try small.layout($0).scaled(by: Metrics.script) }
        let below = try sub.map { try small.layout($0).scaled(by: Metrics.script) }
        let isTall = base.ascent > Script.tallestLetter
        let up = isTall ? max(Script.up, base.ascent - Script.drop.up) : Script.up
        let least = isTall ? max(Script.down, base.descent + Script.drop.down) : Script.down
        // Two scripts on one letter keep apart.
        let clash = above.flatMap { above in below.map { Script.gap - (up - above.descent) + $0.ascent } } ?? 0
        let x = base.width + Script.space
        let all = [base, above?.moved(x: x, y: up), below?.moved(x: x, y: -max(least, clash))].compactMap { $0 }
        return MathLayout(all, width: x + max(below?.width ?? 0, above?.width ?? 0) + Script.space)
    }

    // MARK: Fences

    private func fenced(_ parts: [MathLayout], _ left: String, _ middles: [String], _ right: String) throws -> MathLayout {
        let size = parts.reduce(Metrics.lowestFence) { $0.union(.init(ascent: $1.ascent, descent: $1.descent)) }
        var row = [try delimiter(left, size, isLeft: true)]
        for (index, part) in parts.enumerated() {
            row.append(part)
            guard index < middles.count else { continue }
            let middle = try delimiter(middles[index], size)
            row.append(middle.moved(x: Metrics.aroundMiddle).widened(by: Metrics.aroundMiddle * 2))
        }
        return .row(row + [try delimiter(right, size, isLeft: false)])
    }

    /// One delimiter around something of this size. `isLeft` is nil for one in the middle.
    private func delimiter(_ name: String, _ size: MathGrid.RowSize, isLeft: Bool? = nil) throws -> MathLayout {
        guard name != "." else { return .empty }
        let half = max(size.ascent - Metrics.axis, size.descent + Metrics.axis)
        if let delimiter = MathDelimiter(name), let layout = delimiter.layout(half: half, axis: Metrics.axis) {
            guard let isLeft else { return layout }
            return layout.moved(x: isLeft ? 0 : delimiter.inside).widened(by: delimiter.inside)
        }
        func em(_ value: CGFloat) -> String { "\((Double(value) * 1000).rounded() / 1000)em" }
        let content = "\\rule[\(em(-size.descent))]{0em}{\(em(size.ascent + size.descent))}"
        let spaced = name.last?.isLetter == true ? name + " " : name
        return try ink(isLeft == false ? #"\left.\#(content)\right\#(spaced)"# : #"\left\#(spaced)\#(content)\right."#)
    }

    // MARK: Tables

    private static let aligned: Set<String> = [
        "aligned", "align", "alignat", "alignedat", "split", "gather", "gathered", "eqnarray", "multline", "equation",
    ]

    /// Sets the entries of a table.
    static func cell(isDisplay: Bool) -> MathComposer { MathComposer(isDisplay: isDisplay) }

    private func table(_ table: LaTeXTable) throws -> MathLayout {
        let isAligned = Self.aligned.contains(table.name)
        let cell = Self.cell(isDisplay: isDisplay && (isAligned || table.name == "dcases"))
        let cells = try matrices.cells[table] ?? table.rows.map { try $0.map { try cell.layout($0) } }
        let content = MathGrid(table, cells: cells, isAligned: isAligned, least: matrices.cells[table].flatMap { _ in matrices.rows[cells.count] }).layout()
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
