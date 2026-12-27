/// Finds where lines of a board line up: at the relation that a statement turns on.
enum MathRelations {
    /// The index of the main relation, or nil. An "&" wins. Otherwise it is the first of the loosest ones outside brackets.
    /// An implication at the very start only connects the line to the one above, so it counts only when nothing else does.
    static func main(in nodes: [LaTeXNode]) -> Int? {
        if let mark = nodes.firstIndex(of: .mark) { return mark }
        let found = relations(in: nodes)
        let start = nodes.firstIndex { !isSpace($0) }
        let inside = found.filter { $0.index != start || $0.strength != .implication }
        guard let loosest = inside.map(\.strength).max() else { return found.first?.index }
        return inside.first { $0.strength == loosest }?.index
    }

    /// The part before the main relation, and the parts that each start with a relation as strong as it.
    static func split(_ nodes: [LaTeXNode]) -> (lead: [LaTeXNode], tail: [[LaTeXNode]]) {
        guard let main = main(in: nodes) else { return (nodes, []) }
        let lead = Array(nodes[..<main])
        let rest = nodes[main...].filter { $0 != .mark }
        let found = relations(in: rest)
        guard let first = found.first else { return (lead, [rest]) }
        let cuts = found.dropFirst().filter { $0.strength == first.strength && first.index == 0 }.map(\.index)
        let edges = [0] + cuts + [rest.count]
        let style = lead.filter { [#"\displaystyle"#, #"\textstyle"#].map(LaTeXNode.symbol).contains($0) }
        return (lead, zip(edges, edges.dropFirst()).map { style + rest[$0..<$1] })
    }

    static func kind(of node: LaTeXNode) -> MathVocabulary.Kind {
        switch node {
        case let .symbol(symbol): return MathVocabulary.kind(of: symbol)
        case let .scripts(base?, _, _): return kind(of: base)
        case let .command(name, _, arguments):
            if name == "mathrel" { return .relation(.equal) }
            if MathVocabulary.growingArrows.keys.contains(name) { return .relation(.weak) }
            guard ["overset", "underset", "stackrel"].contains(name), arguments[1].count == 1 else { return .other }
            return kind(of: arguments[1][0])
        default: return .other
        }
    }

    static func isArrow(_ node: LaTeXNode) -> Bool {
        switch node {
        case let .symbol(symbol): return symbol == #"\to"# || (symbol.hasSuffix("arrow") && kind(of: node) == .relation(.weak))
        case let .command(name, _, arguments):
            guard !MathVocabulary.growingArrows.keys.contains(name) else { return true }
            guard let last = arguments.last, last.count == 1 else { return false }
            return isArrow(last[0])
        case let .scripts(base?, _, _): return isArrow(base)
        default: return false
        }
    }

    private typealias Found = (index: Int, strength: MathVocabulary.Relation)

    /// Relations outside brackets, in the first of several statements that has any.
    private static func relations(in nodes: [LaTeXNode]) -> [Found] {
        var (found, depth): ([Found], Int) = ([], 0)
        for (index, node) in nodes.enumerated() {
            if depth == 0, !found.isEmpty, [#"\quad"#, #"\qquad"#].map(LaTeXNode.symbol).contains(node) { break }
            switch kind(of: node) {
            case .open: depth += 1
            case .close: depth = max(0, depth - 1)
            case let .relation(strength): if depth == 0 { found.append((index, strength)) }
            case .other: break
            }
        }
        return found
    }

    private static func isSpace(_ node: LaTeXNode) -> Bool {
        guard case let .symbol(symbol) = node else { return false }
        return [#"\,"#, #"\:"#, #"\;"#, #"\!"#, #"\ "#, #"\quad"#, #"\qquad"#, #"\displaystyle"#, #"\textstyle"#].contains(symbol)
    }
}
