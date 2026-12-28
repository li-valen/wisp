import Foundation

enum FormulaToken: Equatable {
    case number(Double)
    case name(String)
    case sign(Character)

    var text: String {
        switch self {
        case let .number(value): return String(value)
        case let .name(name): return name
        case let .sign(sign): return String(sign)
        }
    }
}

enum FormulaLexer {
    private static let signs = Set("+-*/^(),!'=")
    /// What people type for the same thing.
    private static let spellings: [(String, String)] = [
        ("**", "^"), ("−", "-"), ("–", "-"), ("·", "*"), ("×", "*"), ("⋅", "*"), ("÷", "/"), ("π", "pi"), ("√", "sqrt"), ("²", "^2"), ("³", "^3"),
        ("’", "'"), ("′", "'"), ("[", "("), ("]", ")"), ("{", "("), ("}", ")"),
    ]

    static func tokens(in source: String) throws -> [FormulaToken] {
        let plain = spellings.reduce(source) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        var (tokens, rest): ([FormulaToken], Substring) = ([], plain[...])
        var openBars = 0
        while let character = rest.first {
            if character == " " || character == "\t" {
                rest = rest.dropFirst()
            } else if character.isASCII, character.isNumber || character == "." {
                tokens.append(try takeNumber(&rest))
            } else if character.isASCII, character.isLetter {
                tokens += takeName(&rest)
            } else if character == "|" {
                let isOpening = openBars == 0 || !endsFactor(tokens)
                tokens += isOpening ? [.name(Function.abs.rawValue), .sign("(")] : [.sign(")")]
                openBars += isOpening ? 1 : -1
                rest = rest.dropFirst()
            } else if signs.contains(character) {
                tokens.append(.sign(character))
                rest = rest.dropFirst()
            } else {
                throw FormulaError.unexpected(String(character))
            }
        }
        return tokens
    }

    /// Whether something is complete here. Then an open bar closes: `|x|+|y|`. After an operator another one opens, as in `||x|-1|`.
    private static func endsFactor(_ tokens: [FormulaToken]) -> Bool {
        switch tokens.last {
        case let .sign(sign): return sign == ")" || sign == "!" || sign == "'"
        case .number, .name: return true
        case nil: return false
        }
    }

    private static func isDigit(_ character: Character) -> Bool { character.isASCII && character.isNumber }

    /// `2e3` is a number, and `2e` is twice e.
    private static func takeNumber(_ rest: inout Substring) throws -> FormulaToken {
        var digits = rest.prefix { isDigit($0) || $0 == "." }
        let after = rest[digits.endIndex...]
        if after.first == "e" {
            let sign = after.dropFirst().first.map { $0 == "-" || $0 == "+" } ?? false
            let power = after.dropFirst(sign ? 2 : 1).prefix(while: isDigit)
            if !power.isEmpty { digits = rest[..<power.endIndex] }
        }
        guard let value = Double(digits), value.isFinite else { throw FormulaError.unexpected(String(digits)) }
        rest = rest[digits.endIndex...]
        return .number(value)
    }

    /// A name made of coordinates alone, such as `xy`, is their product.
    private static func takeName(_ rest: inout Substring) -> [FormulaToken] {
        let name = rest.prefix { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
        rest = rest[name.endIndex...]
        let isProduct = name.count > 1 && name.allSatisfy { $0 == "x" || $0 == "y" }
        return isProduct ? name.map { .name(String($0)) } : [.name(String(name))]
    }
}
