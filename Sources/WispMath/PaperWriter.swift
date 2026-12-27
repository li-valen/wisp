/// Writes a tree as LaTeX that people would write: only commands of amsmath and amssymb, and blanks where they help to read it.
struct PaperWriter {
    /// A part of a formula with what decides about the blanks around it.
    private struct Piece {
        enum Role { case relation, binary, open, close, comma, gap, sign, name, block, ordinary }
        let text: String
        let role: Role
    }

    /// In scripts, blanks only stand where LaTeX needs them.
    var isTight = false

    func write(_ nodes: [LaTeXNode]) throws -> String {
        let nodes = Self.pmods(in: Self.withScripts(Self.withTypings(Self.withoutSetSpaces(nodes))))
        let pieces = try nodes.map { Piece(text: try write($0), role: Self.role(of: $0)) }.filter { !$0.text.isEmpty }
        return pieces.indices.map { index in
            guard index > 0 else { return pieces[index].text }
            // A plus or minus belongs to what follows when nothing stands before it.
            let before = pieces[index - 1]
            let isSign = before.role == .binary && (index < 2 || Self.takesSign(after: pieces[index - 2]))
            return (needsBlank(before, pieces[index], isSign: isSign) ? " " : "") + pieces[index].text
        }.joined()
    }

    private func scripted(_ nodes: [LaTeXNode]) throws -> String {
        let text = try PaperWriter(isTight: true).write(nodes)
        if text == #"\ast"# { return "*" }
        return text.count == 1 && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } ? text : "{\(text)}"
    }

    // MARK: Blanks

    private func needsBlank(_ before: Piece, _ next: Piece, isSign: Bool) -> Bool {
        let endsInCommand = before.text.contains(#/\\[A-Za-z]+$/#)
        let startsWithLetter = next.text.first.map { $0.isASCII && $0.isLetter } ?? false
        if endsInCommand, startsWithLetter { return true }
        guard !isTight else { return false }
        if [.relation, .comma, .gap].contains(before.role) || [.relation, .gap].contains(next.role) { return true }
        let startsWithCommand = next.text.contains(#/^\\[A-Za-z]/#)
        // "\langle v \rangle" has blanks inside, and "(v)" has none.
        if before.role == .open { return before.text.contains(#/^\\[A-Za-z]/#) }
        if next.role == .close { return startsWithCommand }
        if next.role == .comma { return false }
        if before.role == .binary { return !isSign }
        if next.role == .binary || before.role == .sign || before.role == .block || next.role == .block { return true }
        if before.role == .name || endsInCommand { return startsWithLetter || startsWithCommand || next.text.first?.isNumber ?? false }
        return startsWithCommand && before.text.last.map { $0.isLetter || ")]}'".contains($0) } ?? false
    }

    private static func takesSign(after piece: Piece) -> Bool { [.relation, .binary, .open, .comma, .gap].contains(piece.role) }

    private static func role(of node: LaTeXNode) -> Piece.Role {
        if isGap(node) { return .gap }
        switch MathRelations.kind(of: node) {
        case .relation: return .relation
        case .open: return .open
        case .close: return .close
        case .other: break
        }
        switch node {
        case .table, .fence, .text: return .block
        case let .scripts(base?, _, _): return role(of: base)
        case let .command(name, _, _): return name.hasPrefix("operatorname") || name == "varinjlim" || name == "varprojlim" ? .name : .ordinary
        case let .symbol(symbol): return role(of: symbol)
        case .group, .scripts, .mark: return .ordinary
        }
    }

    private static func role(of symbol: String) -> Piece.Role {
        if symbol == "," || symbol == ";" { return .comma }
        if symbol == "+" || symbol == "-" { return .binary }
        if symbol == #"\lvert"# || symbol == #"\lVert"# { return .open }
        if symbol == #"\rvert"# || symbol == #"\rVert"# { return .close }
        let command = symbol.hasPrefix("\\") ? symbol : PaperSigns.character(symbol.first ?? " ") ?? symbol
        let name = command.split(separator: "\\").first.map(String.init) ?? ""
        if MathVocabulary.largeSymbol(name) != nil { return .sign }
        if MathVocabulary.isLargeOperator("\\" + name) { return .name }
        return MathVocabulary.isBinary(name) ? .binary : .ordinary
    }

    static func isSpace(_ node: LaTeXNode) -> Bool {
        [#"\,"#, #"\:"#, #"\;"#, #"\!"#, #"\ "#, #"\>"#].map(LaTeXNode.symbol).contains(node) || isGap(node)
    }

    private static func isGap(_ node: LaTeXNode) -> Bool {
        [#"\quad"#, #"\qquad"#, #"\displaystyle"#, #"\textstyle"#].map(LaTeXNode.symbol).contains(node)
    }

    // MARK: What the parser made of the source

    /// Without the thin spaces that the parser puts inside the braces of a set. It would add them again.
    private static func withoutSetSpaces(_ nodes: [LaTeXNode]) -> [LaTeXNode] {
        guard nodes.contains(where: LaTeXParser.isCondition) else { return nodes }
        var (kept, open): ([LaTeXNode], [(index: Int, hasCondition: Bool)]) = ([], [])
        for node in nodes {
            if node == .symbol(#"\}"#), let set = open.popLast(), set.hasCondition, kept.count > set.index + 1 {
                if kept.last == LaTeXParser.thinSpace { kept.removeLast() }
                if kept.count > set.index + 1, kept[set.index + 1] == LaTeXParser.thinSpace { kept.remove(at: set.index + 1) }
            }
            if LaTeXParser.isCondition(node), let last = open.indices.last { open[last].hasCondition = true }
            if node == .symbol(#"\{"#) { open.append((kept.count, false)) }
            kept.append(node)
        }
        return kept
    }

    /// The parser makes the colon of `f: V \to W` punctuation, but not in front of a typed "→".
    private static func withTypings(_ nodes: [LaTeXNode]) -> [LaTeXNode] {
        guard nodes.contains(.symbol(":")), nodes.contains(.symbol("→")) else { return nodes }
        func decides(_ node: LaTeXNode) -> Bool {
            MathRelations.kind(of: node) == .relation(.equal) || MathRelations.isArrow(node) || node == .symbol("→")
        }
        return nodes.enumerated().map { index, node in
            let isTyping = node == .symbol(":") && nodes[(index + 1)...].first(where: decides) == .symbol("→")
            return isTyping ? .symbol(#"\colon"#) : node
        }
    }

    /// `x²` and `90\degree` with real superscripts.
    private static func withScripts(_ nodes: [LaTeXNode]) -> [LaTeXNode] {
        guard nodes.contains(where: { PaperSigns.script($0) != nil }) else { return nodes }
        return nodes.reduce(into: []) { written, node in
            guard let script = PaperSigns.script(node) else { return written.append(node) }
            let (sub, sup) = script.isRaised ? (nil, script.nodes) : (script.nodes, nil)
            switch written.last {
            // Another small sign of the same kind goes on with the script.
            case let .scripts(base, oldSub, oldSup)?:
                written[written.count - 1] = .scripts(base: base, sub: joined(oldSub, sub), sup: joined(oldSup, sup))
            case let last? where !isBare(last): written[written.count - 1] = .scripts(base: last, sub: sub, sup: sup)
            default: written.append(.scripts(base: nil, sub: sub, sup: sup))
            }
        }
    }

    private static func joined(_ a: [LaTeXNode]?, _ b: [LaTeXNode]?) -> [LaTeXNode]? { a == nil && b == nil ? nil : (a ?? []) + (b ?? []) }

    /// Whether a script cannot stand on it.
    private static func isBare(_ node: LaTeXNode) -> Bool {
        guard node != .mark, !isSpace(node) else { return true }
        if case .relation = MathRelations.kind(of: node) { return true }
        return MathRelations.kind(of: node) == .open
    }

    private static let mod = LaTeXNode.symbol(#"\mathrm{mod}"#), wide = LaTeXNode.symbol(#"\;"#)

    /// The parser takes `\pmod{n}` apart. This puts it back together.
    private static func pmods(in nodes: [LaTeXNode]) -> [LaTeXNode] {
        guard let start = nodes.indices.first(where: { Array(nodes[$0...].prefix(4)) == [wide, .symbol("("), mod, wide] }) else { return nodes }
        var depth = 1
        let inside = nodes[(start + 4)...]
        guard let end = inside.firstIndex(where: { node in
            if node == .symbol("(") { depth += 1 }
            if node == .symbol(")") { depth -= 1 }
            return depth == 0
        }) else { return nodes }
        return nodes[..<start] + [.command("pmod", option: nil, arguments: [Array(inside[..<end])])] + pmods(in: Array(nodes[(end + 1)...]))
    }
}

// MARK: - Nodes

extension PaperWriter {
    private func write(_ node: LaTeXNode) throws -> String {
        switch node {
        case .mark: return ""
        case let .symbol(symbol): return try write(symbol: symbol)
        case let .group(nodes): return "{\(try write(nodes))}"
        case let .text(command, words): return "\\\(command){\(try PaperWords.escaped(words))}"
        case let .scripts(base, sub, sup): return try write(base, sub: sub, sup: sup)
        case let .fence(fence): return try write(fence)
        case let .table(table): return try write(table)
        case let .command(name, option, arguments): return try write(name, option, arguments)
        }
    }

    private func write(symbol: String) throws -> String {
        guard symbol.hasPrefix("\\") else {
            if let command = symbol.first.flatMap(PaperSigns.character) { return command }
            guard let character = symbol.first, !character.isASCII else { return symbol }
            // Only letters that every LaTeX has in its text font.
            guard character.isLetter, let scalar = character.unicodeScalars.first, scalar.value < 0x250 else {
                throw LaTeXError("no LaTeX for a sign")
            }
            return #"\text{\#(character)}"#
        }
        let name = String(symbol.dropFirst())
        if name.hasPrefix("not ") { return try PaperSigns.negated(String(name.dropFirst(4))) }
        if name.first?.isLetter != true || name.contains("{") { return symbol }
        let command = String(name.prefix { $0.isLetter })
        guard command.count < name.count else { return try PaperSigns.command(name) }
        let rest = String(name.dropFirst(command.count))
        return MathVocabulary.sizes.contains(command) ? "\\" + command + (try delimiter(rest)) : try PaperSigns.command(command) + rest
    }

    private func write(_ base: LaTeXNode?, sub: [LaTeXNode]?, sup: [LaTeXNode]?) throws -> String {
        let isEmpty = base == nil || base == .group([])
        let isSmall = base.map { PaperSigns.script($0) != nil } ?? false
        let letter = isEmpty ? "{}" : isSmall ? "{\(try write([base ?? .mark]))}" : try write(base ?? .mark)
        let primes = (sup ?? []).prefix { $0 == .symbol(#"\prime"#) }.count
        let rest = Array((sup ?? []).dropFirst(primes))
        let low = try sub.map { "_" + (try scripted($0)) } ?? ""
        return letter + low + String(repeating: "'", count: primes) + (rest.isEmpty ? "" : "^" + (try scripted(rest)))
    }

    private func write(_ name: String, _ option: [LaTeXNode]?, _ arguments: [[LaTeXNode]]) throws -> String {
        let tight = PaperWriter(isTight: true)
        switch name {
        case "operatorname", "operatorname*":
            let word = try tight.write(arguments[0])
            return [#"inj\ lim"#: #"\injlim"#, #"proj\ lim"#: #"\projlim"#][word] ?? "\\\(name){\(word)}"
        case "cancel", "bcancel", "xcancel": return "{\(try write(arguments[0]))}"
        case "bra": return try write([.symbol(#"\langle"#)] + arguments[0] + [.symbol(#"\rvert"#)])
        case "ket": return try write([.symbol(#"\lvert"#)] + arguments[0] + [.symbol(#"\rangle"#)])
        case "braket": return try write([.symbol(#"\langle"#)] + arguments[0] + [.symbol(#"\vert"#)] + arguments[1] + [.symbol(#"\rangle"#)])
        case "mathscr": return #"\mathcal{\#(try tight.write(arguments[0]))}"#
        // The letters of amssymb with a double stroke are capitals. Other characters would come out as arrows.
        case "mathbb" where !Self.isCapital(arguments[0]):
            return arguments[0] == [.symbol("k")] ? #"\Bbbk"# : #"\mathbf{\#(try tight.write(arguments[0]))}"#
        default: break
        }
        if let arrow = Self.arrows[name] { return try labeled(arrow, above: arguments[0], below: option) }
        let writer = MathVocabulary.fonts[name] != nil ? tight : self
        let written = try arguments.map { "{\(try writer.write($0))}" }
        return "\\" + name + (try option.map { "[\(try tight.write($0))]" } ?? "") + written.joined()
    }

    private static func isCapital(_ nodes: [LaTeXNode]) -> Bool {
        !nodes.isEmpty && nodes.allSatisfy { node in
            guard case let .symbol(symbol) = node, symbol.count == 1, let letter = symbol.first else { return false }
            return letter.isASCII && letter.isUppercase
        }
    }

    /// Arrows with labels that amsmath lacks. The label goes over an arrow that does not grow.
    private static let arrows = [
        "xleftrightarrow": #"\longleftrightarrow"#, "xRightarrow": #"\Longrightarrow"#, "xLeftarrow": #"\Longleftarrow"#,
        "xLeftrightarrow": #"\Longleftrightarrow"#, "xmapsto": #"\longmapsto"#, "xhookrightarrow": #"\hookrightarrow"#,
        "xhookleftarrow": #"\hookleftarrow"#, "xtwoheadrightarrow": #"\twoheadrightarrow"#, "xrightarrowtail": #"\rightarrowtail"#,
        "xlongequal": "=",
    ]

    private func labeled(_ arrow: String, above: [LaTeXNode], below: [LaTeXNode]?) throws -> String {
        let (over, under) = (try write(above), try below.map(write) ?? "")
        let raised = over.isEmpty ? arrow : #"\overset{\#(over)}{\#(arrow)}"#
        return under.isEmpty ? raised : #"\underset{\#(under)}{\#(raised)}"#
    }
}

// MARK: - Fences and tables

extension PaperWriter {
    private func delimiter(_ written: String) throws -> String {
        let known = [#"\lt"#: #"\langle"#, #"\gt"#: #"\rangle"#, "<": #"\langle"#, ">": #"\rangle"#][written]
        if let known { return known }
        if PaperSigns.missing.contains(String(written.dropFirst())) { throw LaTeXError("no plain LaTeX for \(written)") }
        return written
    }

    private func write(_ fence: LaTeXFence) throws -> String {
        let left = try delimiter(fence.left)
        let middles = try fence.middles.map { #"\middle"# + (try delimiter($0)) } + [#"\right"# + (try delimiter(fence.right))]
        // The parser gives a set the same thin spaces here.
        let isSet = left == #"\{"# && fence.right == #"\}"# && (!fence.middles.isEmpty || fence.parts[0].contains(where: LaTeXParser.isCondition))
        let parts = fence.parts.enumerated().map { index, part -> [LaTeXNode] in
            let isFirst = isSet && index == 0 && part.first == LaTeXParser.thinSpace
            let isLast = isSet && index == fence.parts.count - 1 && part.last == LaTeXParser.thinSpace && part.count > (isFirst ? 1 : 0)
            return Array(part.dropFirst(isFirst ? 1 : 0).dropLast(isLast ? 1 : 0))
        }
        let inside = try zip(parts, middles).flatMap { [try write($0), $1] }
        return ([#"\left"# + left] + inside).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static let brackets = [
        "matrix": (".", "."), "pmatrix": ("(", ")"), "bmatrix": ("[", "]"), "Bmatrix": (#"\{"#, #"\}"#), "vmatrix": ("|", "|"),
        "Vmatrix": (#"\|"#, #"\|"#), "cases": (#"\{"#, "."), "rcases": (".", #"\}"#),
    ]

    private func write(_ table: LaTeXTable) throws -> String {
        let name = table.name == "dcases" ? "cases" : table.name
        switch name {
        case "substack": return #"\substack{\#(try rows(of: table, isTight: true))}"#
        case "smallmatrix", "matrix", "pmatrix", "bmatrix", "Bmatrix", "vmatrix", "Vmatrix", "cases":
            // Column types and lines need an array, and so do cases with a third column.
            let isPlain = table.alignments.isEmpty && table.bars.isEmpty && (name != "cases" || table.columnCount <= 2)
            return isPlain ? try block(name, table) : try bracketed(table, Self.brackets[name])
        case "array", "rcases": return try bracketed(table, Self.brackets[name])
        case "gather", "gathered", "equation", "multline": return try block(table.columnCount == 1 ? "gathered" : "aligned", table)
        case "eqnarray" where table.columnCount == 3:
            // Its middle column holds the relation, which starts the second one here.
            let rows = table.rows.map { $0.count == 3 ? [$0[0], $0[1] + $0[2]] : $0 }
            return try block("aligned", LaTeXTable(name: "aligned", alignments: [], bars: [:], rules: table.rules, rows: rows))
        default: return try block("aligned", table)
        }
    }

    private func block(_ name: String, _ table: LaTeXTable, columns: String = "") throws -> String {
        #"\begin{\#(name)}\#(columns) \#(try rows(of: table)) \end{\#(name)}"#
    }

    private func bracketed(_ table: LaTeXTable, _ brackets: (left: String, right: String)?) throws -> String {
        let usual = ["cases", "dcases", "rcases"].contains(table.name) ? LaTeXTable.Alignment.left : .center
        let letters = (0 ..< max(table.columnCount, table.alignments.count)).map { column -> String in
            let bars = String(repeating: "|", count: table.bars[column] ?? 0)
            switch column < table.alignments.count ? table.alignments[column] : usual {
            case .left: return bars + "l"
            case .center: return bars + "c"
            case .right: return bars + "r"
            }
        }
        let last = String(repeating: "|", count: table.bars[letters.count] ?? 0)
        let array = try block("array", table, columns: "{\(letters.joined())\(last)}")
        guard let brackets, brackets != (".", ".") else { return array }
        return #"\left\#(brackets.left) \#(array) \right\#(brackets.right)"#
    }

    private func rows(of table: LaTeXTable, isTight: Bool = false) throws -> String {
        let writer = PaperWriter(isTight: isTight)
        let rows = try table.rows.enumerated().map { index, row -> String in
            let cells = try row.map { try writer.write($0) }
            // After a row break, LaTeX would read a bracket as a distance.
            let first = cells.first.map { $0.hasPrefix("[") ? "{}" + $0 : $0 } ?? ""
            let line = ([first] + cells.dropFirst().flatMap { ["&", $0] }).filter { !$0.isEmpty }.joined(separator: " ")
            return table.rules.contains(index) ? #"\hline "# + line : line
        }
        let end = table.rules.contains(table.rows.count) ? #" \\ \hline"# : ""
        return rows.joined(separator: #" \\ "#) + end
    }
}
