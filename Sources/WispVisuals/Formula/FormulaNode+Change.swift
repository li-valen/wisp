/// Other formulas made from one.
extension FormulaNode {
    /// With another formula wherever this name stands for a value.
    func replacing(_ name: String, with other: FormulaNode) -> FormulaNode {
        func inside(_ node: FormulaNode) -> FormulaNode { node.replacing(name, with: other) }
        switch self {
        case .number: return self
        case let .name(own): return own == name ? other : self
        case let .call(function, arguments): return .call(function, arguments.map(inside))
        case let .derivative(function, order, argument): return .derivative(function, order: order, inside(argument))
        case let .negated(node): return .negated(inside(node))
        case let .factorial(node): return .factorial(inside(node))
        case let .binary(operation, left, right): return .binary(operation, inside(left), inside(right))
        case let .pair(left, right): return .pair(inside(left), inside(right))
        case let .sum(index, from, to, body): return .sum(index, from: inside(from), to: inside(to), index == name ? body : inside(body))
        }
    }

    /// `2/3` as two whole numbers without a common part. Nil for everything else, `0.5` and `x/3` among it.
    var fraction: (top: Int, bottom: Int)? {
        switch self {
        case let .negated(node): return node.fraction.map { (-$0.top, $0.bottom) }
        case let .binary(.over, left, right):
            guard let top = left.whole, let bottom = right.whole, bottom != 0 else { return nil }
            let shared = Self.divisor(abs(top), abs(bottom)) * (bottom < 0 ? -1 : 1)
            return (top / shared, bottom / shared)
        default: return nil
        }
    }

    private var whole: Int? {
        switch self {
        case let .number(value): return value == value.rounded() && abs(value) < 1e6 ? Int(value) : nil
        case let .negated(node): return node.whole.map { -$0 }
        default: return nil
        }
    }

    private static func divisor(_ first: Int, _ second: Int) -> Int { second == 0 ? max(first, 1) : divisor(second, first % second) }
}
