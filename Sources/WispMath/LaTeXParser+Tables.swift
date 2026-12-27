extension LaTeXParser {
    private static let rules: Set<String> = ["hline", "cline", "hdashline", "toprule", "midrule", "bottomrule"]
    private static let singles: Set<String> = ["equation", "gather", "gathered", "multline"]

    /// Cells up to a token that ends the table, which stays in place.
    mutating func rows() throws -> (rows: [[[LaTeXNode]]], rules: Set<Int>) {
        var (rows, rules): ([[[LaTeXNode]]], Set<Int>) = ([], [])
        var count = 0
        while true {
            try skipRules { rules.insert(rows.count) }
            var row = [try sequence()]
            while next == .column {
                _ = pop()
                row.append(try sequence())
            }
            count += row.count
            guard count <= Self.maxCells else { throw LaTeXError("too many cells") }
            let isLast = next != .row
            if !(isLast && row == [[]]) { rows.append(row) }
            if isLast { return (rows, rules) }
            _ = pop()
            _ = rawOption { $0.contains(#/^\s*-?[0-9.]+\s*(pt|em|ex|mm|cm|in|mu)\s*$/#) }
        }
    }

    private mutating func skipRules(_ found: () -> Void) throws {
        skipSpaces()
        while case let .command(name)? = next, Self.rules.contains(name) {
            _ = pop()
            if name == "cline" { _ = try rawArgument() }
            found()
            skipSpaces()
        }
    }

    mutating func environment() throws -> [LaTeXNode] {
        let written = try rawArgument()
        let name = written.filter { $0 != "*" }
        guard MathVocabulary.environments.contains(name) else { throw LaTeXError("unknown environment \(written)") }
        var columns = ColumnSpecification()
        if name == "array" { columns = try ColumnSpecification(rawArgument()) }
        if name.hasPrefix("alignat") || name == "alignedat" { _ = try rawArgument() }
        if let option = rawOption({ $0.contains(#/^[lcrtb|: ]+$/#) }), MathVocabulary.matrices.contains(name) {
            columns = try ColumnSpecification(option)
        }
        let table = try rows()
        try expect(.command("end"))
        guard try rawArgument() == written else { throw LaTeXError("\\end does not match") }
        let count = table.rows.map(\.count).max() ?? 0
        if Self.singles.contains(name), table.rows.count <= 1 { return Array((table.rows.first ?? []).joined()) }
        // One letter in the option of a starred matrix means every column.
        let alignments = written.hasSuffix("*") && columns.alignments.count == 1
            ? Array(repeating: columns.alignments[0], count: count) : columns.alignments
        return [.table(LaTeXTable(name: name, alignments: alignments, bars: columns.bars, rules: table.rules, rows: table.rows))]
    }

    mutating func substack() throws -> LaTeXTable {
        try expect(.open)
        let table = try rows()
        try expect(.close)
        return LaTeXTable(name: "substack", alignments: [], bars: [:], rules: [], rows: table.rows)
    }
}

/// The columns of an array, as in `{cc|c}`.
struct ColumnSpecification: Equatable {
    private(set) var alignments: [LaTeXTable.Alignment] = []
    private(set) var bars: [Int: Int] = [:]

    init() {}

    init(_ source: String) throws {
        try read(Array(source.filter { !$0.isWhitespace })[...])
    }

    private mutating func read(_ source: ArraySlice<Character>, isRepeated: Bool = false) throws {
        var rest = source
        while let character = rest.popFirst() {
            switch character {
            case "l": alignments.append(.left)
            case "c": alignments.append(.center)
            case "r": alignments.append(.right)
            case "|", ":": bars[alignments.count, default: 0] += 1
            case "p", "m", "b":
                _ = try Self.group(&rest)
                alignments.append(.left)
            case "@", "!", ">", "<": _ = try Self.group(&rest)
            case "*" where !isRepeated:
                guard let count = Int(String(try Self.group(&rest))), (1...40).contains(count) else { throw LaTeXError("bad repeat") }
                let part = try Self.group(&rest)
                for _ in 0..<count { try read(part, isRepeated: true) }
            default: throw LaTeXError("unknown column \(character)")
            }
            guard alignments.count <= 40 else { throw LaTeXError("too many columns") }
        }
    }

    private static func group(_ rest: inout ArraySlice<Character>) throws -> ArraySlice<Character> {
        guard rest.popFirst() == "{", let end = rest.firstIndex(of: "}") else { throw LaTeXError("bad column specification") }
        let group = rest[..<end]
        rest = rest[(end + 1)...]
        return group
    }
}
