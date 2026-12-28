/// Reads a formula from left to right. Every step can throw, and then the whole line is left out.
struct FormulaParser {
    private static let deepest = 40
    private static let mostPrimes = 3

    private var rest: ArraySlice<FormulaToken>
    private var depth = 0

    static func node(from tokens: ArraySlice<FormulaToken>) throws -> FormulaNode {
        guard !tokens.isEmpty else { throw FormulaError.empty }
        var parser = FormulaParser(rest: tokens)
        let node = try parser.sum()
        if let left = parser.rest.first { throw FormulaError.unexpected(left.text) }
        return node
    }

    /// The parts between the signs that stand outside all brackets, such as the two sides of `x^2+y^2=1`.
    static func parts(of tokens: [FormulaToken], at sign: Character) -> [ArraySlice<FormulaToken>] {
        var (parts, start, depth) = ([ArraySlice<FormulaToken>](), 0, 0)
        for (index, token) in tokens.enumerated() {
            if token == .sign("(") { depth += 1 }
            if token == .sign(")") { depth -= 1 }
            guard token == .sign(sign), depth == 0 else { continue }
            parts.append(tokens[start ..< index])
            start = index + 1
        }
        return parts + [tokens[start...]]
    }

    private init(rest: ArraySlice<FormulaToken>) { self.rest = rest }

    private mutating func take(_ sign: Character) -> Bool {
        guard rest.first == .sign(sign) else { return false }
        rest = rest.dropFirst()
        return true
    }

    private mutating func close() throws {
        guard take(")") else { throw rest.first.map { .unexpected($0.text) } ?? FormulaError.unclosed }
    }

    // MARK: - From the loosest to the tightest

    private mutating func sum() throws -> FormulaNode {
        depth += 1
        defer { depth -= 1 }
        guard depth <= Self.deepest else { throw FormulaError.tooLong }
        var node = try product()
        while true {
            if take("+") {
                node = .binary(.plus, node, try product())
            } else if take("-") {
                node = .binary(.minus, node, try product())
            } else {
                return node
            }
        }
    }

    /// Two factors next to each other are multiplied, from left to right: `1/2x` is half of x.
    private mutating func product() throws -> FormulaNode {
        var node = try signed()
        while true {
            if take("*") {
                node = .binary(.times, node, try signed())
            } else if take("/") {
                node = .binary(.over, node, try signed())
            } else if startsFactor {
                node = .binary(.times, node, try power())
            } else {
                return node
            }
        }
    }

    private var startsFactor: Bool {
        switch rest.first {
        case .name, .sign("("): return true
        default: return false
        }
    }

    /// A minus sign holds less tightly than a power: `-x^2` is `-(x^2)`.
    private mutating func signed() throws -> FormulaNode {
        var isNegative = false
        while true {
            if take("-") { isNegative.toggle() } else if !take("+") { break }
        }
        let node = try power()
        return isNegative ? .negated(node) : node
    }

    private mutating func power() throws -> FormulaNode {
        var base = try atom()
        while take("!") { base = .factorial(base) }
        guard take("^") else { return base }
        depth += 1
        defer { depth -= 1 }
        guard depth <= Self.deepest else { throw FormulaError.tooLong }
        return .binary(.power, base, try signed())
    }

    private mutating func atom() throws -> FormulaNode {
        switch rest.popFirst() {
        case let .number(value): return .number(value)
        case let .name(name): return try named(name)
        case .sign("("):
            let node = try sum()
            let isPlace = take(",")
            let result = isPlace ? FormulaNode.pair(node, try sum()) : node
            try close()
            return result
        case let token?: throw FormulaError.unexpected(token.text)
        case nil: throw FormulaError.unclosed
        }
    }

    // MARK: - Names

    private mutating func named(_ name: String) throws -> FormulaNode {
        if FormulaWords.constants[name] != nil || FormulaWords.variables.contains(name) { return .name(name) }
        if name == FormulaWords.sum { return try series() }
        if Function.named(name) != nil { return try function(name) }
        let primes = rest.prefix { $0 == .sign("'") }.count
        rest = rest.dropFirst(primes)
        if primes > 0 {
            guard primes <= Self.mostPrimes, let argument = try arguments().first else { throw FormulaError.wrongArguments(name) }
            return .derivative(name, order: primes, argument)
        }
        return rest.first == .sign("(") ? .call(name, try arguments()) : .name(name)
    }

    /// `sin(x)`, and `sin^2(x)` for its square. `sin^-1(x)` could mean two things, so it means neither.
    private mutating func function(_ name: String) throws -> FormulaNode {
        var power: Double?
        if take("^") {
            guard case let .number(value)? = rest.popFirst(), value > 0 else { throw FormulaError.unexpected(name + "^") }
            power = value
        }
        let arguments = try arguments()
        guard arguments.count == (Function.named(name)?.takesTwo == true ? 2 : 1) else { throw FormulaError.wrongArguments(name) }
        let call = FormulaNode.call(name, arguments)
        return power.map { .binary(.power, call, .number($0)) } ?? call
    }

    private mutating func arguments() throws -> [FormulaNode] {
        guard take("(") else { throw rest.first.map { .unexpected($0.text) } ?? FormulaError.unclosed }
        var nodes = [try sum()]
        while take(",") { nodes.append(try sum()) }
        try close()
        return nodes
    }

    private mutating func series() throws -> FormulaNode {
        let parts = try arguments()
        guard parts.count == 4, case let .name(index) = parts[0], FormulaWords.isFree(index) else {
            throw FormulaError.wrongArguments(FormulaWords.sum)
        }
        return .sum(index, from: parts[1], to: parts[2], parts[3])
    }
}
