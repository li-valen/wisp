extension LaTeXParser {
    mutating func command(_ name: String) throws -> [LaTeXNode] {
        if let nodes = try punctuation(name) { return nodes }
        if let other = MathSymbols.aliases[name] { return try command(other) }
        if let count = MathVocabulary.ignored[name] ?? MathVocabulary.ignored[name.filter { $0 != "*" }] {
            for _ in 0..<count { _ = try rawArgument() }
            return []
        }
        if let limits = MathSymbols.operators[name] { return [Self.named(name, hasLimits: limits)] }
        if let style = MathVocabulary.texts[name] { return try words(style) }
        if let font = MathVocabulary.fonts[name] { return [.command(font, option: nil, arguments: [try argument()])] }
        if MathVocabulary.sizes.contains(name) { return [.symbol("\\" + name + (try delimiter()))] }
        if MathSymbols.table[name] != nil { return [.symbol("\\" + name)] }
        if let nodes = try structure(name) { return nodes }
        guard MathVocabulary.isKnown(name) else { throw LaTeXError("unknown command \(name)") }
        return [.symbol("\\" + name)]
    }

    /// Commands of one character that is not a letter.
    private func punctuation(_ name: String) throws -> [LaTeXNode]? {
        guard let first = name.first, name.count == 1, !first.isLetter else {
            if name.isEmpty { throw LaTeXError("nothing after a backslash") }
            return nil
        }
        if "{}|,:;>! #%&_$".contains(first) { return [.symbol("\\" + name)] }
        if "()[]".contains(first) { return [] }
        throw LaTeXError("unknown command \(name)")
    }

    private mutating func structure(_ name: String) throws -> [LaTeXNode]? {
        switch name {
        case "begin": return try environment()
        case "left", "mleft": return [try fence()]
        case "operatorname", "operatorname*", "mathop*":
            let content = try argument()
            if content.count == 1, case .command = content[0] { return content }
            return [.command(name == "operatorname" ? name : "operatorname*", option: nil, arguments: [content])]
        case "sqrt": return [.command(name, option: try option(), arguments: [try argument()])]
        case "substack": return [.table(try substack())]
        case "not": return [try negation()]
        case "pmod": return [.symbol(#"\;"#), .symbol("("), .symbol(#"\mathrm{mod}"#), .symbol(#"\;"#)] + (try argument()) + [.symbol(")")]
        case "hspace", "hspace*", "mspace":
            _ = try rawArgument()
            return [.symbol(#"\quad"#)]
        case "varinjlim", "varprojlim":
            return [.command(name, option: nil, arguments: [])]
        case _ where MathVocabulary.growingArrows.keys.contains(name):
            return [.command(name, option: try option(), arguments: [try argument()])]
        case _ where MathVocabulary.oneArgument.contains(name): return [.command(name, option: nil, arguments: [try argument()])]
        case _ where MathVocabulary.twoArguments.contains(name):
            return [.command(name, option: nil, arguments: [try argument(), try argument()])]
        default: return nil
        }
    }

    static func named(_ name: String, hasLimits: Bool) -> LaTeXNode {
        let words = ["injlim": "inj lim", "projlim": "proj lim", "Span": "span", "spn": "span"][name] ?? name
        return .command(hasLimits ? "operatorname*" : "operatorname", option: nil, arguments: [words.map { .symbol($0 == " " ? #"\ "# : String($0)) }])
    }

    private mutating func option() throws -> [LaTeXNode]? {
        skipSpaces()
        guard next == .character("[") else { return nil }
        _ = pop()
        let nodes = try sequence(stopsAtBracket: true)
        try expect(.character("]"))
        return nodes
    }

    private mutating func negation() throws -> LaTeXNode {
        let argument = try argument()
        guard argument.count == 1, case let .symbol(symbol) = argument[0] else { throw LaTeXError("nothing to negate") }
        let name = symbol.hasPrefix("\\") ? String(symbol.dropFirst()) : symbol
        if name == "exists" { return .symbol(#"\nexists"#) }
        if MathSymbols.negated[name] != nil || MathVocabulary.canNegate(name) { return .symbol(#"\not "# + symbol) }
        throw LaTeXError("cannot negate \(symbol)")
    }
}

// MARK: - Fences

private extension LaTeXParser {
    mutating func delimiter() throws -> String {
        skipSpaces()
        guard let token = pop(), let delimiter = MathVocabulary.delimiter(token) else { throw LaTeXError("missing delimiter") }
        return delimiter
    }

    mutating func fence() throws -> LaTeXNode {
        let left = try delimiter()
        var parts = [try sequence()]
        var middles: [String] = []
        while next == .command("middle") {
            _ = pop()
            middles.append(try delimiter())
            parts.append(try sequence())
        }
        guard let end = pop(), end == .command("right") || end == .command("mright") else { throw LaTeXError("missing \\right") }
        let right = try delimiter()
        let isSet = left == #"\{"# && right == #"\}"# && (!middles.isEmpty || parts[0].contains(where: Self.isCondition))
        if isSet {
            parts[0] = [Self.thinSpace] + parts[0]
            parts[parts.count - 1] += [Self.thinSpace]
        }
        return .fence(LaTeXFence(left: left, right: right, middles: middles, parts: parts))
    }
}

// MARK: - Words

private extension LaTeXParser {
    /// Words may contain math between dollar signs, which becomes nodes of its own.
    mutating func words(_ style: String) throws -> [LaTeXNode] {
        skipSpaces()
        guard next == .open else { return try argument() }
        _ = pop()
        var (nodes, words, open): ([LaTeXNode], String, Int) = ([], "", 1)
        func flushed() -> [LaTeXNode] { words.isEmpty ? nodes : nodes + [.text(command: style, words: words)] }
        while let token = pop() {
            switch token {
            case .open: open += 1
            case .close:
                open -= 1
                if open == 0 { return flushed() }
            case .character("$"):
                nodes = flushed() + (try inlineMath())
                words = ""
            case let .command(name) where name.first?.isLetter == true:
                nodes = flushed() + (try nested { try $0.command(name) })
                words = ""
            case let .command(name): words += name
            case .space: words += " "
            case let .character(character): words.append(character)
            case .sub: words += "_"
            case .column: words += "&"
            case .sup, .row: throw LaTeXError("math in words")
            }
        }
        throw LaTeXError("missing closing brace")
    }

    mutating func inlineMath() throws -> [LaTeXNode] {
        guard let end = remaining.firstIndex(of: .character("$")) else { throw LaTeXError("missing $") }
        var inner = LaTeXParser(inner: Array(remaining[..<end]), depth: innerDepth)
        let nodes = try inner.sequence()
        guard inner.next == nil else { throw LaTeXError("unexpected \(inner.next.map { "\($0)" } ?? "")") }
        skip(to: end + 1)
        return nodes
    }
}
