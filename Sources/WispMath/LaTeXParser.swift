/// Reads LaTeX into a tree, or throws. Strict about structure: what it returns is balanced, bounded and made of known
/// commands, so the typesetter can neither fail nor trap on it. Lenient about habits that would not compile in LaTeX.
struct LaTeXParser {
    static let maxLength = 4_000
    private static let maxDepth = 60
    static let maxCells = 400

    private let tokens: [LaTeXToken]
    private var position = 0
    private var depth = 0

    static func parse(_ source: String) throws -> [LaTeXNode] {
        guard source.utf8.count <= maxLength else { throw LaTeXError("too long") }
        var parser = LaTeXParser(tokens: LaTeXLexer.tokens(in: source))
        let table = try parser.rows()
        guard parser.next == nil, table.rules.isEmpty else { throw LaTeXError("unexpected \(parser.next.map { "\($0)" } ?? "line")") }
        guard table.rows.count <= 1 else { return [.table(LaTeXTable(name: "aligned", alignments: [], bars: [:], rules: [], rows: table.rows))] }
        return Array((table.rows.first ?? []).joined(separator: [.mark]))
    }

    private init(tokens: [LaTeXToken]) { self.tokens = tokens }

    /// Reads math inside words, which is already some way down.
    init(inner tokens: [LaTeXToken], depth: Int) {
        self.tokens = tokens
        self.depth = depth
    }

    var innerDepth: Int { depth }
    var remaining: ArraySlice<LaTeXToken> { tokens[position...] }

    mutating func skip(to index: Int) { position = index }
}

// MARK: - Tokens

extension LaTeXParser {
    var next: LaTeXToken? { position < tokens.count ? tokens[position] : nil }

    mutating func pop() -> LaTeXToken? {
        guard let token = next else { return nil }
        position += 1
        return token
    }

    mutating func skipSpaces() {
        while next == .space { position += 1 }
    }

    mutating func expect(_ token: LaTeXToken) throws {
        skipSpaces()
        guard pop() == token else { throw LaTeXError("missing \(token)") }
    }

    /// The text between braces as it was written.
    mutating func rawArgument() throws -> String {
        try expect(.open)
        var (raw, open) = ("", 1)
        while let token = pop() {
            if token == .open { open += 1 }
            if token == .close { open -= 1 }
            if open == 0 { return raw }
            raw += token.source
        }
        throw LaTeXError("missing closing brace")
    }

    /// The text between brackets, if they come next and `isWanted` accepts it.
    mutating func rawOption(_ isWanted: (String) -> Bool) -> String? {
        let start = position
        skipSpaces()
        guard pop() == .character("["), let end = tokens[position...].firstIndex(of: .character("]")) else {
            position = start
            return nil
        }
        let raw = tokens[position..<end].map(\.source).joined()
        position = isWanted(raw) ? end + 1 : start
        return isWanted(raw) ? raw : nil
    }
}

private extension LaTeXToken {
    var source: String {
        switch self {
        case let .command(name): return "\\" + name
        case let .character(character): return String(character)
        case .space: return " "
        case .open: return "{"
        case .close: return "}"
        case .sup: return "^"
        case .sub: return "_"
        case .column: return "&"
        case .row: return #"\\"#
        }
    }
}

// MARK: - Sequences

extension LaTeXParser {
    private static let stops: Set<String> = ["right", "mright", "middle", "end", "hline", "cline", "hdashline", "toprule", "midrule", "bottomrule"]

    /// Everything up to a token that belongs to someone else, which stays in place.
    mutating func sequence(stopsAtBracket: Bool = false) throws -> [LaTeXNode] {
        try nested { parser in
            var nodes: [LaTeXNode] = []
            while let token = parser.next, !Self.isStop(token, stopsAtBracket) {
                parser.position += 1
                nodes = try parser.appending(token, to: nodes)
            }
            return Self.spacedSets(Self.tidied(nodes))
        }
    }

    /// One argument: a group, or a single token with what belongs to it.
    mutating func argument() throws -> [LaTeXNode] {
        skipSpaces()
        guard let token = pop(), !Self.isStop(token, false) else { throw LaTeXError("missing argument") }
        guard token != .open else {
            let nodes = try sequence()
            try expect(.close)
            return nodes
        }
        return try nested { try $0.primary(token) }
    }

    /// Every recursion passes here, so no input can overflow the stack.
    mutating func nested(_ body: (inout LaTeXParser) throws -> [LaTeXNode]) throws -> [LaTeXNode] {
        depth += 1
        defer { depth -= 1 }
        guard depth <= Self.maxDepth else { throw LaTeXError("too deep") }
        return try body(&self)
    }

    private static func isStop(_ token: LaTeXToken, _ stopsAtBracket: Bool) -> Bool {
        switch token {
        case .close, .column, .row: return true
        case let .command(name): return stops.contains(name)
        case .character("]"): return stopsAtBracket
        default: return false
        }
    }

    private mutating func appending(_ token: LaTeXToken, to nodes: [LaTeXNode]) throws -> [LaTeXNode] {
        switch token {
        case .space: return nodes
        case .sup: return Self.scripted(nodes, sup: try argument())
        case .sub: return Self.scripted(nodes, sub: try argument())
        case .character("'"), .character("’"), .character("′"): return Self.scripted(nodes, sup: [.symbol(#"\prime"#)])
        case .command("limits"): return Self.limited(nodes, "\\limits")
        case .command("nolimits"): return Self.limited(nodes, "\\nolimits")
        case let .command(name) where MathVocabulary.infix[name] != nil:
            let below = try sequence()
            return [.command(MathVocabulary.infix[name] ?? "frac", option: nil, arguments: [nodes, below])]
        case let .command(name) where MathVocabulary.switches[name] != nil:
            return nodes + [.command(MathVocabulary.switches[name] ?? "mathrm", option: nil, arguments: [try sequence()])]
        default: return nodes + (try primary(token))
        }
    }

    private mutating func primary(_ token: LaTeXToken) throws -> [LaTeXNode] {
        switch token {
        case .open:
            let nodes = try sequence()
            try expect(.close)
            return [.group(nodes)]
        case .character("$"): return []
        case let .character(character): return [.symbol(MathSymbols.characters[character] ?? String(character))]
        case let .command(name): return try nested { try $0.command(name) }
        default: throw LaTeXError("unexpected \(token)")
        }
    }

    /// Adds to the scripts that are there, so that `f'^2` works.
    private static func scripted(_ nodes: [LaTeXNode], sub: [LaTeXNode]? = nil, sup: [LaTeXNode]? = nil) -> [LaTeXNode] {
        func joined(_ a: [LaTeXNode]?, _ b: [LaTeXNode]?) -> [LaTeXNode]? { a == nil && b == nil ? nil : (a ?? []) + (b ?? []) }
        switch nodes.last {
        case nil, .mark: return nodes + [.scripts(base: nil, sub: sub, sup: sup)]
        case let .scripts(base, oldSub, oldSup):
            return nodes.dropLast() + [.scripts(base: base, sub: joined(oldSub, sub), sup: joined(oldSup, sup))]
        case let last?: return nodes.dropLast() + [.scripts(base: last, sub: sub, sup: sup)]
        }
    }

    /// `\limits` only means something after a large operator, and the typesetter refuses it elsewhere.
    private static func limited(_ nodes: [LaTeXNode], _ limits: String) -> [LaTeXNode] {
        switch nodes.last {
        case let .symbol(symbol) where MathVocabulary.isLargeOperator(symbol): return nodes.dropLast() + [.symbol(symbol + limits)]
        case let .command("operatorname", _, arguments) where limits == "\\limits":
            return nodes.dropLast() + [.command("operatorname*", option: nil, arguments: arguments)]
        default: return nodes
        }
    }

    /// The braces of a set such as `\{ x \mid x > 0 \}` get a little space inside, as is usual where there is a condition.
    private static func spacedSets(_ nodes: [LaTeXNode]) -> [LaTeXNode] {
        guard nodes.contains(where: isCondition) else { return nodes }
        var (spaced, open): ([LaTeXNode], [(index: Int, hasCondition: Bool)]) = ([], [])
        for node in nodes {
            if node == .symbol(#"\}"#), let set = open.popLast(), set.hasCondition {
                spaced.insert(thinSpace, at: set.index + 1)
                spaced.append(thinSpace)
            }
            if isCondition(node), let last = open.indices.last { open[last].hasCondition = true }
            if node == .symbol(#"\{"#) { open.append((spaced.count, false)) }
            spaced.append(node)
        }
        return spaced
    }

    static let thinSpace = LaTeXNode.symbol(#"\,"#)
    static func isCondition(_ node: LaTeXNode) -> Bool { [#"\mid"#, ":", #"\colon"#].map(LaTeXNode.symbol).contains(node) }

    /// `:=` is one symbol, and the colon of `f: V \to W` is punctuation.
    private static func tidied(_ nodes: [LaTeXNode]) -> [LaTeXNode] {
        guard nodes.contains(.symbol(":")) else { return nodes }
        var tidy: [LaTeXNode] = []
        for (index, node) in nodes.enumerated() {
            if node == .symbol("="), nodes[..<index].last == .symbol(":") { continue }
            guard node == .symbol(":") else { tidy.append(node); continue }
            let rest = nodes[(index + 1)...]
            let isDefinition = rest.first == .symbol("=")
            let relation = rest.first { MathRelations.kind(of: $0) == .relation(.equal) || MathRelations.isArrow($0) }
            let isTyping = relation.map(MathRelations.isArrow) ?? false
            tidy.append(.symbol(isDefinition ? #"\coloneqq"# : isTyping ? #"\colon"# : ":"))
        }
        return tidy
    }
}
