/// A formula as a tree. Only what the parser accepts can be in it, so everything built from it is balanced and known.
indirect enum LaTeXNode: Hashable, Sendable {
    /// One character, or one command without arguments, with its backslash.
    case symbol(String)
    case group([LaTeXNode])
    case command(String, option: [LaTeXNode]?, arguments: [[LaTeXNode]])
    /// Upright words. `command` is the text command that sets their style.
    case text(command: String, words: String)
    case scripts(base: LaTeXNode?, sub: [LaTeXNode]?, sup: [LaTeXNode]?)
    case table(LaTeXTable)
    case fence(LaTeXFence)
    /// Where the writer asked for alignment with "&". Draws nothing.
    case mark
}

/// `\left ... \middle ... \right`. Delimiters are written as the typesetter reads them.
struct LaTeXFence: Hashable, Sendable {
    let left: String
    let right: String
    let middles: [String]
    /// One more than there are middles.
    let parts: [[LaTeXNode]]
}

/// A matrix, array, or any other environment of rows and columns.
struct LaTeXTable: Hashable, Sendable {
    enum Alignment: Hashable, Sendable { case left, center, right }

    /// The environment, without a star.
    let name: String
    /// Empty when the environment decides.
    let alignments: [Alignment]
    /// Vertical lines, by the number of columns to their left.
    let bars: [Int: Int]
    /// Horizontal lines, by the number of rows above them.
    let rules: Set<Int>
    let rows: [[[LaTeXNode]]]

    var columnCount: Int { rows.map(\.count).max() ?? 0 }
}

// MARK: - What the typesetter cannot do itself

extension LaTeXTable {
    /// SwiftMath fits the brackets of a matrix to its letters, so that two with as many rows come out in different heights.
    func needsComposer(isTall: Bool) -> Bool {
        Self.boxed.contains(name) || !bars.isEmpty || !rules.isEmpty || !alignments.isEmpty
            || rows.contains { $0.contains { $0.needsComposer(isTall: isTall) } }
    }

    private static let boxed = MathVocabulary.matrices.union(["array", "cases", "dcases", "rcases"])
}

extension LaTeXFence {
    /// The typesetter does not stretch these.
    static let angles: Set<String> = [#"\langle"#, #"\rangle"#, "<", ">"]

    func needsComposer(isTall: Bool) -> Bool {
        isTall || !middles.isEmpty || Self.angles.contains(left) || Self.angles.contains(right) || parts.contains { $0.needsComposer(isTall: isTall) }
    }
}

extension LaTeXNode {
    /// True for tables, `\middle`, the signs in `MathSigns`, and anything around them. In a formula that is tall, also for every
    /// pair of brackets, because SwiftMath puts together the largest ones out of place.
    func needsComposer(isTall: Bool) -> Bool {
        switch self {
        case let .table(table): return table.needsComposer(isTall: isTall)
        case let .fence(fence): return fence.needsComposer(isTall: isTall)
        // SwiftMath puts a power of something in brackets half way down.
        case let .scripts(base, sub, sup):
            return base.map { $0.isBracketed || $0.needsComposer(isTall: isTall) } ?? false || [sub, sup].contains { $0?.needsComposer(isTall: false) ?? false }
        case let .group(nodes): return nodes.needsComposer(isTall: isTall)
        case let .symbol(symbol): return MathSigns.struckTriangle(symbol) != nil
        case let .command(name, _, arguments): return MathSigns.isArrow(name) || MathSigns.isCalligraphic(name, arguments)
        case .text, .mark: return false
        }
    }
}

private extension LaTeXNode {
    var isBracketed: Bool {
        switch self {
        case .fence, .table: return true
        default: return false
        }
    }
}

extension Array where Element == LaTeXNode {
    func needsComposer(isTall: Bool) -> Bool { contains { $0.needsComposer(isTall: isTall) } }
}
