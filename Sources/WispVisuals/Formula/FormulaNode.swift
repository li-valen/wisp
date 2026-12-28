/// The tree of a formula. It can hold numbers, names and the functions below, and nothing else: no assignments, no code.
indirect enum FormulaNode: Equatable, Sendable {
    enum Operation: Character, Sendable { case plus = "+", minus = "-", times = "*", over = "/", power = "^" }

    case number(Double)
    /// A coordinate, a constant, or something on the board.
    case name(String)
    /// `sin(x)`, `f(1+h)`, or a matrix times a vector, `T(u)`.
    case call(String, [FormulaNode])
    /// `f'(1)`, with the number of primes.
    case derivative(String, order: Int, FormulaNode)
    case negated(FormulaNode)
    case binary(Operation, FormulaNode, FormulaNode)
    case factorial(FormulaNode)
    /// A place in brackets, as in `P+(0,1)`.
    case pair(FormulaNode, FormulaNode)
    /// `sum(k,1,n,1/k^2)`
    case sum(String, from: FormulaNode, to: FormulaNode, FormulaNode)

    /// Names that are not bound by a sum, those of functions on the board included, and those built in left out. `e` is among them, because
    /// something on the board may be called that.
    var freeNames: Set<String> {
        switch self {
        case .number: return []
        case let .name(name): return FormulaWords.constants[name] == nil || name == FormulaWords.epsilon ? [name] : []
        case let .call(name, arguments):
            return arguments.reduce(FormulaWords.isBuiltIn(name) ? [] : [name]) { $0.union($1.freeNames) }
        case let .derivative(name, _, argument): return argument.freeNames.union([name])
        case let .negated(node), let .factorial(node): return node.freeNames
        case let .binary(.power, base, exponent) where Self.isEuler(base, to: exponent): return exponent.freeNames
        case let .binary(_, left, right), let .pair(left, right): return left.freeNames.union(right.freeNames)
        case let .sum(index, from, to, body):
            return body.freeNames.subtracting([index]).union(from.freeNames).union(to.freeNames)
        }
    }

    /// `e^x` is a power of Euler's number, whatever else is called e. Everywhere else e is the thing on the board, if there is one: `1+e`, `ln(1+e)`.
    static func isEuler(_ base: FormulaNode, to exponent: FormulaNode) -> Bool {
        base == .name(FormulaWords.epsilon) && !exponent.freeNames.isDisjoint(with: FormulaWords.variables)
    }

    var size: Int {
        switch self {
        case .number, .name: return 1
        case let .call(_, arguments): return arguments.reduce(1) { $0 + $1.size }
        case let .derivative(_, _, node), let .negated(node), let .factorial(node): return 1 + node.size
        case let .binary(_, left, right), let .pair(left, right): return 1 + left.size + right.size
        case let .sum(_, from, to, body): return 1 + from.size + to.size + body.size
        }
    }
}

/// The words that mean the same in every formula.
enum FormulaWords {
    /// The running coordinates. Nothing on a board can be called x or y. A number may be called t, and then t is that number.
    static let across = "x", up = "y", along = "t"
    static let constants: [String: Double] = ["pi": .pi, epsilon: 2.718_281_828_459_045]
    /// Euler's number, unless the board had a number or a place of this name before any formula used it. Then it is that, as an epsilon or the
    /// identity of a group is often called.
    static let epsilon = "e"
    static let variables: Set<String> = [across, up, along]
    static let sum = "sum"
    /// The way from a place to one right beside it, in derivatives.
    static let hair = "@hair"
    /// Functions of vectors: `dot(u,v)`, `det(u,v)` or `det(T)`, `len(u)`.
    static let measures: Set<String> = ["dot", "det", "len"]

    static func isBuiltIn(_ name: String) -> Bool {
        Function.named(name) != nil || measures.contains(name) || name == sum
    }

    /// Whether something that formulas refer to may have this name.
    static func isFree(_ name: String) -> Bool {
        name != across && name != up && (constants[name] == nil || name == epsilon) && !isBuiltIn(name)
    }
}

/// The functions of numbers.
enum Function: String, Sendable {
    case sin, cos, tan, sec, csc, cot, asin, acos, atan, sinh, cosh, tanh, exp, ln, log2, log10
    case sqrt, cbrt, abs, sign, floor, ceil, round
    case atan2, min, max, mod
    // Only made by derivatives. Nobody can write these names.
    /// The sign of a number. Where that is zero, the sign it has a hair further along.
    case side = "@side"
    /// The slope from the right and the one from the left, when they are the same. No value at a corner.
    case agreed = "@agreed"

    /// Other ways to write the same. In mathematics `log` is the natural one.
    private static let others: [String: Function] = ["log": .ln, "arcsin": .asin, "arccos": .acos, "arctan": .atan, "sgn": .sign]

    static func named(_ name: String) -> Function? { Function(rawValue: name) ?? others[name] }

    var takesTwo: Bool {
        switch self {
        case .atan2, .min, .max, .mod, .side, .agreed: return true
        default: return false
        }
    }
}
